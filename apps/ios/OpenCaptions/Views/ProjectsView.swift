import AVFoundation
import OpenCaptionsKit
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// A video picked from Photos, copied to a temporary file the app owns.
struct PickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let copy = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .appendingPathExtension(received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension)
            // The system's file is already a copy of the original, and goes when this closure ends:
            // moved, a video of several GB is not copied a second time.
            do { try FileManager.default.moveItem(at: received.file, to: copy) } catch {
                try FileManager.default.copyItem(at: received.file, to: copy)
            }
            return PickedMovie(url: copy)
        }
    }
}

struct ProjectsView: View {
    @Environment(AppModel.self) private var app
    @State private var picked: PhotosPickerItem?
    @State private var showFileImporter = false
    @State private var importing: String?  // what the spinner says, while there is one
    /// Photos handing over the picked video, which it may first have to fetch from iCloud: minutes, for a
    /// large one. Its own fraction jumps and stands still, so the card shows none, but it can be stopped.
    @State private var handover: Progress?
    @State private var handoverIsSlow = false
    @State private var stopped = false
    @State private var pending: PendingImport?
    @State private var path: [UUID] = []
    @State private var deleting: Project?
    @State private var renaming: Project?
    /// Several videos chosen at once, to caption in one go (on the Mac).
    @State private var batch: BatchVideos?

    private let columns = [GridItem(.adaptive(minimum: 158, maximum: 240), spacing: 14)]

    var body: some View {
        NavigationStack(path: $path) { library }
            // A video opened with the app takes the road of any other: back to the list, and the import screen.
            .task(id: app.incomingVideo) {
                guard let video = app.incomingVideo else { return }
                app.incomingVideo = nil
                path = []
                await load(file: video)
            }
            .modifier(
                ProjectDialogs(
                    deleting: $deleting, pending: $pending, renaming: $renaming, onDelete: { app.delete($0) },
                    choose: { item in Task { await confirm(item) } }))
        #if DEBUG
            // Screenshots on a simulator: open the first project straight away.
            .task(id: app.projects.first?.id) {
                if ProcessInfo.processInfo.environment["OC_OPEN_FIRST"] != nil, path.isEmpty,
                    let first = app.projects.first
                {
                    path.append(first.id)
                }
            }
        #endif
        #if DEBUG
            // Screenshots on a simulator: OC_SHOW_IMPORT=<video> shows the import confirmation for it.
            .task {
                guard let path = ProcessInfo.processInfo.environment["OC_SHOW_IMPORT"] else { return }
                let copy = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).mp4")
                try? FileManager.default.copyItem(at: URL(fileURLWithPath: path), to: copy)
                if let info = try? await VideoProbe.probe(copy) {
                    pending = PendingImport(url: copy, title: "Video 6 Oct 2026", info: info, poster: await PendingImport.poster(of: copy))
                }
            }
        #endif
        .onChange(of: picked) { _, item in
            guard let item else { return }
            Task { await load(item) }
        }
        .modifier(
            VideoFileImport(
                show: $showFileImporter, canImport: path.isEmpty, load: { url in Task { await load(file: url) } },
                loadSeveral: { batch = BatchVideos(files: $0) }))
        #if os(macOS)
            .sheet(item: $batch, onDismiss: app.reload) { videos in
                BatchSheet(files: videos.files).presentationBackground(Theme.background).presentationCornerRadius(24)
            }
        #endif
        .onChange(of: path) { _, path in
            if path.isEmpty { app.reload() }
        }
    }

    /// The header and the grid of projects (or the empty state).
    private var library: some View {
        VStack(spacing: 0) {
            header
            if app.projects.isEmpty { emptyState } else { grid }
        }
        .background(Theme.background.ignoresSafeArea())
        .fadesIntoTabBar()
        .hidesNavigationBar()
        .overlay { if importing != nil { importingCard } }
        .navigationDestination(for: UUID.self) { id in
            if let project = app.projects.first(where: { $0.id == id }) {
                EditorView(
                    model: app.editor(for: project), close: { path.removeAll() },
                    open: { made in
                        app.reload()
                        path = [made.id]
                    })
                    // Another project in its place starts its own player and state.
                    .id(id)
            }
        }
    }

    private var grid: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 18) {
                ForEach(app.projects) { project in
                    NavigationLink(value: project.id) { ProjectCard(project: project) }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Rename", systemImage: "pencil") { renaming = project }
                            // The app's tint is black, which would make the destructive item black too.
                            Button(role: .destructive) { deleting = project } label: {
                                Label("Delete", systemImage: "trash")
                            }
                            .tint(Theme.danger)
                        }
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
        }
        // Under the tab bar, which the content dissolves into (`fadesIntoTabBar`): the scroll view
        // keeps its own inset, so the last row can still be scrolled clear of the bar.
        .contentMargins(.bottom, tabBarClearance, for: .scrollContent)
        .ignoresSafeArea(.container, edges: .bottom)
    }

    // MARK: Pieces

    private var header: some View {
        HStack(spacing: 10) {
            Wordmark()
            Spacer()
            #if os(macOS)
                // The Mac has no tab for Settings: its window opens from here (and with ⌘,).
                SettingsLink { Image(systemName: "gearshape") }
                    .buttonStyle(CircleButtonStyle())
                    .help("Settings")
            #endif
            if !app.projects.isEmpty {
                #if os(macOS)
                    // The Mac imports a file first; the photos are one click away.
                    picker { Image(systemName: "photo.on.rectangle") }
                        .buttonStyle(CircleButtonStyle())
                        .help("Import from Photos")
                    Button { showFileImporter = true } label: { Image(systemName: "plus") }
                        .buttonStyle(CircleButtonStyle(prominent: true))
                        .help("Import Video…")
                #else
                    picker { Image(systemName: "plus") }.buttonStyle(CircleButtonStyle(prominent: true))
                #endif
            }
        }
        .padding(.horizontal, 18)
        .roomForWindowButtons()
        .padding(.top, headerTop)
        .padding(.bottom, 8)
    }

    /// On the Mac the header shares its line with the window's buttons, and is centred on them as the editor's is.
    private var headerTop: CGFloat {
        #if os(macOS)
            8
        #else
            4
        #endif
    }

    /// `.current` hands over the video as it is stored; the default may transcode it first,
    /// which is slow for a long clip.
    private func picker<Label: View>(@ViewBuilder label: @Sendable () -> Label) -> some View {
        PhotosPicker(selection: $picked, matching: .videos, preferredItemEncoding: .current, label: label)
    }

    private var emptyState: some View {
        VStack(spacing: 28) {
            Spacer()
            // A caption as the app draws one: the spoken word in yellow.
            VStack(spacing: 14) {
                Text("Add captions that move")
                    .scaledFont(30, weight: .heavy).multilineTextAlignment(.center)
                    .foregroundStyle(Theme.textPrimary)
                Text(tagline)
                    .foregroundStyle(.white)
                    .scaledFont(17, weight: .semibold)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 18).padding(.vertical, 12)
                    .background(.black.opacity(0.75), in: .rect(cornerRadius: 22))
                    .overlay(RoundedRectangle(cornerRadius: 22).stroke(Theme.stroke, lineWidth: 1))
            }
            Text("Nothing is uploaded: the transcription runs on your device.")
                .scaledFont(14).foregroundStyle(Theme.textSecondary).multilineTextAlignment(.center)
            #if os(macOS)
                VStack(spacing: 12) {
                    Button { showFileImporter = true } label: { Label("Import a video", systemImage: "plus") }
                        .buttonStyle(PrimaryButtonStyle())
                    picker { Label("Import from Photos", systemImage: "photo.on.rectangle") }
                        .buttonStyle(SecondaryButtonStyle())
                }
                .frame(maxWidth: 360)
                .padding(.horizontal, 40)
            #else
                picker {
                    Label("Import a video", systemImage: "plus")
                }
                .buttonStyle(PrimaryButtonStyle())
                .padding(.horizontal, 40)
            #endif
            Spacer()
            Spacer()
        }
        .padding(.horizontal, 24)
    }

    /// One sentence for the translator, with the word to stress marked in bold: it is drawn in the accent.
    private var tagline: AttributedString {
        var text = AttributedString(localized: ThisDevice.tagline)
        for run in text.runs where run.inlinePresentationIntent?.contains(.stronglyEmphasized) == true {
            text[run.range].foregroundColor = Theme.accent
        }
        return text
    }

    private var importingCard: some View {
        VStack(spacing: 12) {
            Spinner()
            Text(importing ?? "").scaledFont(15, weight: .semibold)
            if let handover {
                if handoverIsSlow {
                    Text("Photos may be downloading it from iCloud, which takes a while for a large video.")
                        .scaledFont(13).foregroundStyle(Theme.textSecondary).multilineTextAlignment(.center)
                        .frame(maxWidth: 240).fixedSize(horizontal: false, vertical: true)
                }
                Button("Cancel") {
                    stopped = true
                    handover.cancel()
                }
                .scaledFont(14, weight: .bold).foregroundStyle(Theme.danger)
            }
        }
        .padding(.horizontal, 28).padding(.vertical, 22)
        .background(Theme.raised, in: .rect(cornerRadius: Theme.radius))
        .overlay(RoundedRectangle(cornerRadius: Theme.radius).stroke(Theme.stroke, lineWidth: 1))
    }

    /// A picked video is copied somewhere the app owns and looked at, then the user is shown it and
    /// decides: nothing is imported until they say so.
    private func load(_ item: PhotosPickerItem) async {
        importing = String(localized: "Preparing your video…")
        defer {
            importing = nil
                picked = nil
        }
        let began = Date()
        stopped = false
        guard let movie = await receive(item) else {
            let waited = Int(Date().timeIntervalSince(began))
            Diagnostics.log("import: \(stopped ? "stopped" : "failed") after \(waited) s waiting for Photos")
            if stopped { return }
            app.errorMessage = String(localized: "That video could not be read.")
            return
        }
        let received = Date()
        guard await prepare(movie.url) else { return }
        // Where the wait went, for the diagnostics log: the system handing the video over is the long part.
        Diagnostics.log(
            "import: \(Int(received.timeIntervalSince(began) * 1000)) ms to receive it from Photos, "
                + "\(Int(Date().timeIntervalSince(received) * 1000)) ms to read it")
    }

    /// A video file the user chose or dropped (from Finder, or Files), copied to a file of ours like a picked
    /// one, and then imported by the same road.
    private func load(file: URL) async {
        importing = String(localized: "Preparing your video…")
        defer {
            importing = nil
            }
        // A file picked in a sandboxed app is opened for as long as it is asked for.
        let scoped = file.startAccessingSecurityScopedResource()
        defer { if scoped { file.stopAccessingSecurityScopedResource() } }
        let copy = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(file.pathExtension.isEmpty ? "mov" : file.pathExtension)
        do {
            try await Task.detached { try FileManager.default.copyItem(at: file, to: copy) }.value
        } catch {
            app.errorMessage = String(localized: "That video could not be read.")
            return
        }
        _ = await prepare(copy)
    }

    /// Looks at a video file of ours and shows the import confirmation for it. False if it is not a video.
    private func prepare(_ url: URL) async -> Bool {
        guard let info = try? await VideoProbe.probe(url) else {
            try? FileManager.default.removeItem(at: url)
            app.errorMessage = String(localized: "That file does not look like a video.")
            return false
        }
        pending = PendingImport(
            url: url, title: String(localized: "Video \(Date().formatted(date: .abbreviated, time: .shortened))"),
            info: info, poster: await PendingImport.poster(of: url))
        return true
    }

    /// The picked video as a file of ours, which the system makes (from iCloud if it has to). Nil if it could
    /// not, or was stopped.
    private func receive(_ item: PhotosPickerItem) async -> PickedMovie? {
        handoverIsSlow = false
        let patience = Task {
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { withAnimation { handoverIsSlow = true } }
        }
        defer {
            patience.cancel()
            handover = nil
        }
        return await withCheckedContinuation { (continuation: CheckedContinuation<PickedMovie?, Never>) in
            handover = item.loadTransferable(type: PickedMovie.self) { result in
                continuation.resume(returning: try? result.get())
            }
        }
    }

    private func confirm(_ item: PendingImport) async {
        pending = nil
        importing = String(localized: "Importing…")
        defer { importing = nil }
        let title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if let project = await app.importVideo(
            from: item.url, title: title.isEmpty ? "Untitled" : title, move: true)
        {
            path.append(project.id)
        }
    }
}

// MARK: Project card

struct ProjectCard: View {
    @Environment(AppModel.self) private var app
    let project: Project
    /// What the project takes on disk, once counted (it is off the main thread, and again when the
    /// project changes).
    @State private var bytes: Int64?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Thumbnail(url: app.store.sourceURL(for: project.id))
                .aspectRatio(9.0 / 16.0, contentMode: .fit)
                .overlay(alignment: .topTrailing) {
                    if let seconds = project.videoDuration, seconds > 0 {
                        Text(Self.length(seconds))
                            .scaledFont(12, weight: .bold).monospacedDigit()
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(.black.opacity(0.6), in: .capsule)
                            .padding(8)
                    }
                }
                .clipShape(.rect(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.stroke, lineWidth: 1))
            VStack(alignment: .leading, spacing: 2) {
                Text((app.openEditor(for: project.id)?.project ?? project).title)
                    .scaledFont(15, weight: .semibold).lineLimit(1)
                status.scaledFont(12).foregroundStyle(Theme.textSecondary)
            }
        }
        .contentShape(.rect)
        .task(id: project.updatedAt) {
            let (store, id) = (app.store, project.id)
            bytes = await Task.detached { store.size(of: id) }.value
        }
    }

    private static func length(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    /// What is happening to the project: a transcription in progress, else its size.
    @ViewBuilder private var status: some View {
        if let model = app.openEditor(for: project.id), case .running(let fraction, _) = model.transcription {
            HStack(spacing: 6) {
                Spinner().controlSize(.mini)
                Text(fraction > 0 ? "Transcribing… \(Int(fraction * 100))%" : "Transcribing…")
                    .foregroundStyle(Theme.textSecondary)
            }
        } else if (app.openEditor(for: project.id)?.project ?? project).transcript != nil {
            Text(
                [bytes.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) },
                    project.createdAt.formatted(date: .abbreviated, time: .omitted)]
                    .compactMap { $0 }.joined(separator: " · "))
        } else {
            Text("Not transcribed")
        }
    }
}

/// A frame from near the start of the clip.
private struct Thumbnail: View {
    let url: URL?
    @State private var image: CGImage?

    var body: some View {
        // The shape is the colour's (whatever the proposed size is); the picture only fills it and
        // is cropped to it, so a landscape video cannot widen the card.
        Theme.surface
            .overlay {
                if let image { Image(decorative: image, scale: 1).resizable().scaledToFill() }
            }
            .clipped()
        .task(id: url) {
            guard let url else { return }
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 480, height: 480)
            image = try? await generator.image(at: CMTime(seconds: 0.2, preferredTimescale: 600)).image
        }
    }
}

/// The questions this screen asks: rename a project, delete one, import the video just picked, and report
/// an error. One alert serves the delete question and the error: several `.alert`s on one view compete,
/// and only one of them is reliably shown.
private struct ProjectDialogs: ViewModifier {
    @Environment(AppModel.self) private var app
    @Binding var deleting: Project?
    @Binding var pending: PendingImport?
    @Binding var renaming: Project?
    let onDelete: (Project) -> Void
    let choose: (PendingImport) -> Void

    private enum Prompt {
        case delete(Project)
        case error(String)
    }

    private var prompt: Prompt? {
        if let deleting { return .delete(deleting) }
        if let message = app.errorMessage { return .error(message) }
        return nil
    }

    func body(content: Content) -> some View {
        content
            .alert(
                alertTitle, isPresented: Binding(get: { prompt != nil }, set: { if !$0 { deleting = nil; app.errorMessage = nil } }),
                presenting: prompt
            ) { prompt in
                switch prompt {
                case .delete(let project):
                    Button("Cancel", role: .cancel) {}
                    Button("Delete “\(project.title)”", role: .destructive) { onDelete(project) }
                case .error:
                    Button("OK") {}
                }
            } message: { prompt in
                switch prompt {
                case .delete: Text("The video and its captions are removed from this device.")
                case .error(let message): Text(message)
                }
            }
            .sheet(item: $renaming) { project in
                RenameSheet(project: project) { title in
                    app.rename(project, to: title)
                    renaming = nil
                } cancel: {
                    renaming = nil
                }
                .presentationBackground(Theme.background)
                .presentationCornerRadius(24)
            }
            .sheet(item: $pending) { item in
                ImportConfirmSheet(
                    item: item, choose: choose,
                    cancel: {
                        try? FileManager.default.removeItem(at: item.url)
                        pending = nil
                    })
                .presentationBackground(Theme.background)
                .presentationCornerRadius(24)
            }
    }

    private var alertTitle: String {
        if case .delete = prompt { return String(localized: "Delete this project?") }
        return String(localized: "Something went wrong")
    }
}

/// Renaming a project: its name in a field, selected, with the keyboard up.
struct RenameSheet: View {
    let project: Project
    let save: (String) -> Void
    let cancel: () -> Void
    @State private var title: String
    @State private var selection: TextSelection?
    @FocusState private var focused: Bool

    init(project: Project, save: @escaping (String) -> Void, cancel: @escaping () -> Void) {
        self.project = project
        self.save = save
        self.cancel = cancel
        _title = State(initialValue: project.title)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Rename").scaledFont(22, weight: .heavy)
            TextField("Name", text: $title, selection: $selection)
                .focused($focused)
                .submitLabel(.done)
                .onSubmit { save(title) }
                .scaledFont(18, weight: .semibold)
                .padding(.horizontal, 14).padding(.vertical, 12)
                .background(Theme.raised, in: .rect(cornerRadius: 12))
            HStack(spacing: 10) {
                Button("Cancel", action: cancel).buttonStyle(SecondaryButtonStyle())
                Button("Save") { save(title) }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(.horizontal, 18).padding(.top, 24).padding(.bottom, 8)
        .presentationDetents([.height(210)])
        .presentationDragIndicator(.visible)
        .tint(Theme.accent)
        .onAppear {
            focused = true
            Task {
                try? await Task.sleep(for: .milliseconds(80))
                selection = TextSelection(range: title.startIndex..<title.endIndex)
            }
        }
    }
}

/// Several videos to caption in one go.
struct BatchVideos: Identifiable {
    let id = UUID()
    let files: [URL]
}

/// A video file, from Finder or Files: chosen in a panel (which the menu's Import Video opens too), or dropped
/// on the window.
private struct VideoFileImport: ViewModifier {
    @Binding var show: Bool
    /// False while a project is open: the project list is not what the menu's Import acts on then.
    let canImport: Bool
    let load: (URL) -> Void
    /// Several at once, on the Mac.
    let loadSeveral: ([URL]) -> Void

    #if os(macOS)
        private static let severalAtOnce = true
    #else
        private static let severalAtOnce = false
    #endif

    private func take(_ urls: [URL]) -> Bool {
        guard let first = urls.first else { return false }
        if Self.severalAtOnce, urls.count > 1 { loadSeveral(urls) } else { load(first) }
        return true
    }

    func body(content: Content) -> some View {
        let action = canImport ? MenuAction { show = true } : nil
        return content
            .fileImporter(isPresented: $show, allowedContentTypes: [.movie], allowsMultipleSelection: Self.severalAtOnce) { result in
                if case .success(let urls) = result { _ = take(urls) }
            }
            .dropDestination(for: URL.self) { urls, _ in
                take(urls.filter(\.isFileURL))
            }
            .focusedSceneValue(\.importVideo, action)
    }
}
