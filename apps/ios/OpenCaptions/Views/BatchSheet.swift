#if os(macOS)
    import AppKit
    import OpenCaptionsKit
    import OpenCaptionsTranscription
    import SwiftUI

    /// Caption several videos in one go: one look and one language for all, each saved in the folder chosen.
    /// Each is a project too, so a word the transcription got wrong can be fixed and that video saved again.
    struct BatchSheet: View {
        @Environment(AppModel.self) private var app
        @Environment(\.dismiss) private var dismiss
        @State private var batch: CaptionBatch
        /// The last language and models used, shared with the transcribe screen.
        @AppStorage("transcribeLanguage") private var language = ""
        @AppStorage("transcribeModels") private var rememberedModels = "{}"
        @State private var choice: TranscriptionChoice?
        @State private var models: [TranscriptionChoice.Model] = []
        @State private var look = ""
        @State private var choosingFolder = false
        @State private var showPro = false
        @State private var downloading: Double?
        @State private var failure: String?

        init(files: [URL]) { _batch = State(initialValue: CaptionBatch(files: files)) }

        private var looks: [Preset] {
            (app.savedPresets.presets + app.presets).filter { !app.entitlements.locks(preset: $0) && !app.entitlements.locks(saved: $0, among: app.presets) }
        }
        private var busy: Bool { batch.isRunning || downloading != nil }

        private var request: TranscriptionChoice.Request {
            .init(
                models: models, languages: TranscriptionLanguages.all.map(\.code), language: language.isEmpty ? nil : language,
                model: nil, remembered: (try? JSONDecoder().decode([String: String].self, from: Data(rememberedModels.utf8))) ?? [:])
        }

        var body: some View {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 8) {
                    Text("Caption \(batch.items.count) videos").scaledFont(22, weight: .heavy)
                    if app.entitlements.locksBatch { ProBadge() }
                }
                Text("They are transcribed and saved one after the other, on this Mac. Each is kept as a project too, so you can fix a word and save it again.")
                    .scaledFont(13, weight: .medium).foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 12) {
                    Row("Spoken language") {
                        Picker("Spoken language", selection: $language) {
                            ForEach(TranscriptionLanguages.all) { Text($0.label).tag($0.code) }
                        }
                        .labelsHidden().fixedSize()
                    }
                    Row("Look") {
                        Picker("Look", selection: $look) {
                            ForEach(looks) { preset in
                                Text(preset.id.hasPrefix(SavedPresets.idPrefix) ? "\(preset.name)" : LocalizedStringKey(preset.name)).tag(preset.id)
                            }
                        }
                        .labelsHidden().fixedSize()
                    }
                }
                .scaledFont(15, weight: .medium)
                .disabled(busy)
                .card()
                ScrollView {
                    VStack(spacing: 8) { ForEach(batch.items) { row($0) } }
                }
                if let downloading {
                    HStack(spacing: 10) {
                        Text("Downloading the speech model…").scaledFont(13, weight: .medium)
                        ProgressBar(value: downloading)
                    }
                }
                if let failure { Text(failure).scaledFont(13, weight: .medium).foregroundStyle(Theme.danger) }
                buttons
            }
            .padding(.horizontal, 18).padding(.top, 24).padding(.bottom, 14)
            .frame(width: 520, height: 620)
            .tint(Theme.accent)
            .interactiveDismissDisabled(busy)
            .fileImporter(isPresented: $choosingFolder, allowedContentTypes: [.folder]) { result in
                if case .success(let url) = result { Task { await start(in: url) } }
            }
            .sheet(isPresented: $showPro) { ProSheet() }
            .onAppear { if look.isEmpty { look = app.presets.first?.id ?? "" } }
            .onChange(of: batch.isRunning) { _, running in KeepAwake.set(running) }
            .onDisappear {
                batch.cancel()
                KeepAwake.set(false)
            }
            .task {
                for option in SpeechModels.all { models.append(await TranscriptionLanguages.choice(of: option)) }
            }
            // The engine picks the model for the language, as on the transcribe screen.
            .task(id: request) {
                guard !models.isEmpty, let answer = try? await CaptionEngine.shared.transcriptionChoice(request) else { return }
                choice = answer
                if language.isEmpty { language = answer.language }
            }
        }

        private var buttons: some View {
            HStack(spacing: 10) {
                if busy {
                    Button("Stop") { batch.cancel() }.buttonStyle(SecondaryButtonStyle()).disabled(!batch.isRunning)
                } else if batch.isFinished {
                    Button("Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting(
                            batch.items.compactMap { if case .done(let url) = $0.state { url } else { nil } })
                    }
                    .buttonStyle(SecondaryButtonStyle()).disabled(batch.saved == 0)
                    Button("Done") { dismiss() }.buttonStyle(PrimaryButtonStyle())
                } else {
                    Button("Cancel") { dismiss() }.buttonStyle(SecondaryButtonStyle())
                    Button("Choose a folder and start") {
                        if app.entitlements.locksBatch { showPro = true } else { choosingFolder = true }
                    }
                        .buttonStyle(PrimaryButtonStyle()).disabled(choice == nil)
                }
            }
        }

        private func row(_ item: CaptionBatch.Item) -> some View {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    Text(item.name).scaledFont(14, weight: .semibold).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 8)
                    status(item.state)
                }
                switch item.state {
                case .transcribing(let fraction): ProgressBar(value: fraction / 2)
                case .transcribed: ProgressBar(value: 0.5)
                case .saving(let fraction): ProgressBar(value: 0.5 + fraction / 2)
                case .failed(let reason): Text(reason).scaledFont(12).foregroundStyle(Theme.danger)
                case .waiting, .done: EmptyView()
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .background(Theme.raised, in: .rect(cornerRadius: 12))
            .accessibilityElement(children: .combine)
        }

        @ViewBuilder
        private func status(_ state: CaptionBatch.State) -> some View {
            switch state {
            case .waiting: Text("Waiting").scaledFont(12).foregroundStyle(Theme.textSecondary)
            case .transcribing: Text("Transcribing…").scaledFont(12).foregroundStyle(Theme.textSecondary)
            case .transcribed: Text("Transcribed").scaledFont(12).foregroundStyle(Theme.textSecondary)
            case .saving: Text("Saving…").scaledFont(12).foregroundStyle(Theme.textSecondary)
            case .done: Label("Saved", systemImage: "checkmark").scaledFont(12, weight: .semibold)
            case .failed: Label("Failed", systemImage: "exclamationmark.triangle.fill").scaledFont(12).foregroundStyle(Theme.danger)
            }
        }

        private func start(in folder: URL) async {
            guard let model = choice?.model, let style = looks.first(where: { $0.id == look })?.config else { return }
            failure = nil
            if !app.transcriber.isDownloaded(model) {
                downloading = 0
                defer { downloading = nil }
                do {
                    try await app.transcriber.download(model) { fraction in Task { @MainActor in downloading = fraction } }
                } catch {
                    failure = String(localized: "The model could not be downloaded: \(error.localizedDescription)")
                    return
                }
            }
            batch.start(savingTo: folder, steps: app.batchSteps(style: style, model: model, language: language))
        }
    }

    private struct BatchProblem: LocalizedError { let errorDescription: String? }

    extension AppModel {
        #if DEBUG
            /// OC_BATCH=<folder>: captions the videos in it into its `out` folder at launch, with no window
            /// needed, and writes what became of each to out/log.txt.
            func runBatchForTesting() async {
                guard let path = ProcessInfo.processInfo.environment["OC_BATCH"] else { return }
                let folder = URL(fileURLWithPath: path), out = folder.appendingPathComponent("out")
                let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
                let batch = CaptionBatch(files: files.filter { !$0.hasDirectoryPath })
                if let fonts = Bundle.main.url(forResource: "fonts", withExtension: nil) {
                    _ = try? await CaptionEngine.shared.registerBundledFonts(in: fonts)
                }
                batch.start(savingTo: out, steps: batchSteps(style: defaultStyle, model: SpeechModels.appleSpeechID, language: "en"))
                while batch.isRunning { try? await Task.sleep(for: .milliseconds(300)) }
                try? batch.items.map { "\($0.name): \($0.state)" }.joined(separator: "\n")
                    .write(to: out.appendingPathComponent("log.txt"), atomically: true, encoding: .utf8)
            }
        #endif

        /// The app's own import, transcription and save, for a batch.
        func batchSteps(style: StyleConfig, model: String, language: String) -> CaptionBatch.Steps {
            let label = String(localized: "captioned")
            return .init(
                transcribe: { [self] file, progress in
                    let scoped = file.startAccessingSecurityScopedResource()
                    defer { if scoped { file.stopAccessingSecurityScopedResource() } }
                    guard (try? await VideoProbe.probe(file)) != nil else {
                        throw BatchProblem(errorDescription: String(localized: "That file does not look like a video."))
                    }
                    var project = try await store.importVideo(
                        from: file, title: file.deletingPathExtension().lastPathComponent, style: style, zones: SafeZones.builtin())
                    do {
                        guard let source = store.sourceURL(for: project.id) else { throw CocoaError(.fileNoSuchFile) }
                        project.transcript = try await EditorModel.transcript(
                            of: source, with: transcriber, model: model, language: language, progress: { fraction, _ in progress(fraction) })
                        return try store.save(project)
                    } catch {
                        // A video that could not be transcribed leaves no empty project behind.
                        try? store.delete(project.id)
                        throw error
                    }
                },
                release: { [self] in await transcriber.releaseModels() },
                save: { [self] project, folder, progress in
                    guard let source = store.sourceURL(for: project.id) else { throw CocoaError(.fileNoSuchFile) }
                    let options = entitlements.limit(.standard, for: project)
                    let made = try await CaptionExporter(fonts: fontCache).export(
                        project: project, source: source, in: store.rendersDirectory(for: project.id), options: options, progress: progress)
                    let scoped = folder.startAccessingSecurityScopedResource()
                    defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
                    let file = CaptionBatch.destination(for: project.title, label: label, extension: made.pathExtension, in: folder)
                    try FileManager.default.copyItem(at: made, to: file)
                    return file
                })
        }
    }
#endif
