import Foundation
import Observation
import OpenCaptionsKit
import OpenCaptionsTranscription

/// What the whole app shares: where projects live, the presets, the transcriber and
/// the font cache. Per-project state lives in `EditorModel`.
@MainActor @Observable
final class AppModel {
    let store: ProjectStore
    let transcriber: LocalTranscriber
    let fontCache: FontCache
    let fontCatalog: FontCatalog
    private let serverSettings = ServerSettings(secrets: KeychainSecretStore())
    /// Another OpenCaptions server to transcribe on, once one is connected.
    private(set) var serverConnection: ServerConnection?
    /// Whether transcription goes to that server (always false with none connected).
    private(set) var useServer = false
    /// A server named by a pairing link, until the user says whether to use it.
    var pendingConnection: ServerConnection?
    /// A video handed over from outside the app, waiting for the project list to take it.
    var incomingVideo: URL?
    /// Tiles of the presets drawn by the engine, made once.
    let presetPreviews = PresetPreviews()
    private(set) var presets: [Preset] = []
    /// A preset from a link the app was opened with, until the user says whether to keep it.
    var pendingPreset: SharedPreset?
    /// Why a shared preset could not be opened or kept, while the user is told.
    var presetProblem: String?
    /// The user's own presets, kept on this device.
    let savedPresets: SavedPresets
    private(set) var projects: [Project] = []
    var errorMessage: String?
    /// What this build lets the user do. Builds from source have everything; an App Store build
    /// (compiled with `APPSTORE`) starts free until a purchase says otherwise. A debug build can be
    /// set to either from Settings, or with `OC_TIER=free|pro`, to try both.
    var entitlements = AppModel.startingEntitlements()
    #if APPSTORE
        /// Pro as a purchase: what is owned decides `entitlements`.
        let purchases = Purchases()
    #endif
    /// One model per open project, kept for the life of the app: a transcription or an
    /// autosave in progress must not end because the user went back to the list.
    @ObservationIgnored private var editors: [UUID: EditorModel] = [:]

    init() {
        let fm = FileManager.default
        guard let support = try? fm.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        else { fatalError("Application Support is unavailable") }
        store = ProjectStore(root: support.appendingPathComponent("Projects", isDirectory: true))
        // Weights are large and re-downloadable: never in a backup.
        transcriber = LocalTranscriber(modelsDirectory: support.appendingPathComponent("Models", isDirectory: true))
        fontCache = FontCache(directory: support.appendingPathComponent("Fonts", isDirectory: true))
        fontCatalog = FontCatalog(directory: support.appendingPathComponent("Fonts", isDirectory: true))
        serverConnection = serverSettings.connection
        useServer = serverSettings.useServer
        presets = (try? Presets.builtin()) ?? []
        savedPresets = SavedPresets(file: support.appendingPathComponent("Presets.json"))
        #if APPSTORE
            purchases.onChange = { [weak self] owned in self?.entitlements = owned ? .pro : .free }
            purchases.start()
        #endif
        Diagnostics.recordUncaughtExceptions()
        Diagnostics.log("launch")
        #if DEBUG && os(macOS)
            Task { await runBatchForTesting() }
        #endif
    }

    private static func startingEntitlements() -> Entitlements {
        #if DEBUG
            let chosen = ProcessInfo.processInfo.environment["OC_TIER"] ?? UserDefaults.standard.string(forKey: "debug.tier")
            if let chosen { return chosen == "free" ? .free : .pro }
        #endif
        #if APPSTORE
            return .free
        #else
            return .pro
        #endif
    }

    #if DEBUG
        func setTier(_ tier: Entitlements) {
            entitlements = tier
            UserDefaults.standard.set(tier.isPro ? "pro" : "free", forKey: "debug.tier")
        }
    #endif

    /// A transcriber for the connected server, whatever the remembered choice: for a transcription
    /// that picks the server just once.
    var serverTranscriber: ServerTranscriber? {
        serverConnection.map { ServerTranscriber(connection: $0) }
    }

    func connect(_ connection: ServerConnection) {
        serverSettings.save(connection)
        serverConnection = connection
        useServer = true
    }

    func disconnectServer() {
        serverSettings.disconnect()
        serverConnection = nil
        useServer = false
    }

    func setUseServer(_ use: Bool) {
        guard serverConnection != nil else { return }
        serverSettings.useServer = use
        useServer = use
    }

    /// Something opened with the app: a video from another app or from Files, a preset someone shared, or a
    /// pairing link, which is asked about before it is trusted with the user's audio.
    func handle(link: URL) {
        if link.isFileURL {
            incomingVideo = link
        } else if let connection = ServerConnection.parse(link: link) {
            pendingConnection = connection
        } else if SharedPreset.isLink(link) {
            Task {
                do {
                    pendingPreset = try await CaptionEngine.shared.preset(from: link)
                } catch {
                    presetProblem = String(
                        localized: "This link holds no preset, or it was made by a newer version of OpenCaptions.")
                }
            }
        }
    }

    /// Keeps the preset a link brought with the user's own.
    func keep(_ shared: SharedPreset) {
        do {
            try savedPresets.save(name: shared.name, config: shared.config)
        } catch {
            presetProblem = SavedPresets.explain(error)
        }
    }

    /// The application default style: the first preset, as on the web.
    var defaultStyle: StyleConfig {
        guard let first = presets.first else { fatalError("presets.json is missing from the app bundle") }
        return first.config
    }

    func bootstrap() async {
        if let fonts = Bundle.main.url(forResource: "fonts", withExtension: nil) {
            _ = try? await CaptionEngine.shared.registerBundledFonts(in: fonts)
        }
        reload()
        #if DEBUG
            await seedForScreenshots()
        #endif
        // No speech model is loaded at launch: one is hundreds of MB (and the Neural Engine's own memory
        // besides), which a phone opened only to save a video needs more. The transcribe sheet starts
        // loading the chosen model as it opens.
    }

    func editor(for project: Project) -> EditorModel {
        if let existing = editors[project.id] { return existing }
        let model = EditorModel(project: project, store: store)
        editors[project.id] = model
        return model
    }

    /// The model of a project already opened this session, for the list to show its progress.
    func openEditor(for id: UUID) -> EditorModel? { editors[id] }

    func reload() {
        projects = store.list()
    }

    func importVideo(from url: URL, title: String, move: Bool = false) async -> Project? {
        do {
            let project = try await store.importVideo(
                from: url, title: title, style: defaultStyle, zones: SafeZones.builtin(), move: move)
            reload()
            return project
        } catch {
            errorMessage = String(localized: "Could not import that video: \(error.localizedDescription)")
            return nil
        }
    }

    /// Renames a project: through its editor if one is open (which owns the file while it is),
    /// else straight in the store.
    func rename(_ project: Project, to title: String) {
        if let editor = openEditor(for: project.id) {
            editor.rename(to: title)
        } else {
            let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, name != project.title else { return }
            do {
                var stored = try store.load(project.id)
                stored.title = name
                stored.updatedAt = Date()
                _ = try store.save(stored)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
        reload()
    }

    func delete(_ project: Project) {
        editors[project.id]?.cancelTranscription()
        editors[project.id] = nil
        do {
            try store.delete(project.id)
        } catch {
            errorMessage = error.localizedDescription
        }
        reload()
    }

    #if DEBUG
        /// For screenshots on a simulator: `SIMCTL_CHILD_OC_SEED_VIDEO=<clip>` (and
        /// `OC_SEED_TRANSCRIPT=<json>`, and `OC_SEED_PRESET=<id>` for its look) makes a project from host
        /// files on first launch (`OC_RESET` first removes any others); the UI tests start the app this way.
        private func seedForScreenshots() async {
            let env = ProcessInfo.processInfo.environment
            // OC_RESET: start from no projects, so a UI test always begins from the same place.
            if env["OC_RESET"] != nil {
                for project in projects { try? store.delete(project.id) }
                reload()
            }
            guard projects.isEmpty, let video = env["OC_SEED_VIDEO"],
                var project = await importVideo(from: URL(fileURLWithPath: video), title: "Demo clip")
            else { return }
            if let path = env["OC_SEED_TRANSCRIPT"],
                let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
                let transcript = try? JSONDecoder().decode(Transcript.self, from: data)
            {
                project.transcript = transcript
            }
            if let id = env["OC_SEED_PRESET"], let preset = presets.first(where: { $0.id == id }) {
                project.styleConfig = preset.config
            }
            // OC_SEED_FONT_SIZE: the caption at that size, as someone pinching it larger would leave it. A
            // wide video's captions start small, since the engine scales them with the frame's height.
            if let size = env["OC_SEED_FONT_SIZE"].flatMap(Int.init) {
                project.styleConfig.fontSize = size
            }
            _ = try? store.save(project)
            reload()
        }
    #endif
}
