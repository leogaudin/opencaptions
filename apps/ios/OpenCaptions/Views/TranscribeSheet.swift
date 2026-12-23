import OpenCaptionsKit
import OpenCaptionsTranscription
import SwiftUI
import UniformTypeIdentifiers

/// Two steps, as on the web, chosen by the same code (`TranscriptionChoice`, the engine's): first where to
/// transcribe and the spoken language, from every language a model here covers; then a model among those that
/// cover it, one recommended, and the download if it is not here yet. Models are fetched on demand, never
/// bundled, and a metered connection asks first. Someone with subtitles already can caption from their file
/// instead, in the language chosen.
struct TranscribeSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let model: EditorModel

    /// Remembered between runs: someone who picks Spanish once is probably transcribing Spanish.
    @AppStorage("transcribeLanguage") private var language = ""
    /// The model last used for each language (a JSON object), so a choice made once is the one offered next.
    @AppStorage("transcribeModels") private var rememberedModels = "{}"
    /// A model picked in this sheet, until the language changes.
    @State private var pickedModel: String?
    /// What to offer, from the engine; nil until it has answered.
    @State private var choice: TranscriptionChoice?
    @State private var models: [TranscriptionChoice.Model] = []
    /// The model being downloaded, which is not the one chosen once another is picked, and how far it is.
    @State private var download: (model: SpeechModel, fraction: Double)?
    @State private var downloadTask: Task<Void, Never>?
    @State private var askAboutData = false
    @State private var failure: String?
    @State private var connecting = false
    @State private var showModels = false
    @State private var search = ""
    @State private var pickingSubtitles = false

    /// The model to use: the engine's answer (picked, remembered or recommended).
    private var modelID: String { choice?.model ?? (onServer ? serverModels?.defaultModel ?? "" : SpeechModels.defaultID) }
    private var chosen: SpeechModel { SpeechModels.model(modelID) ?? SpeechModels.all[0] }
    /// Where this transcription goes: what Settings says until the user changes it here, which applies
    /// to this one only.
    @State private var sourceChoice: Bool?
    /// With a server in use, nothing is downloaded: it has its own models and runs them.
    private var onServer: Bool { (sourceChoice ?? app.useServer) && app.serverConnection != nil }
    private var downloaded: Bool { onServer || app.transcriber.isDownloaded(modelID) }
    private var busy: Bool { download != nil || model.isTranscribing }
    @State private var serverModels: ServerCapabilities?
    @State private var serverProblem: String?

    private var remembered: [String: String] {
        (try? JSONDecoder().decode([String: String].self, from: Data(rememberedModels.utf8))) ?? [:]
    }

    private var request: TranscriptionChoice.Request {
        .init(
            models: models, languages: TranscriptionLanguages.all.map(\.code), language: language.isEmpty ? nil : language,
            model: pickedModel, remembered: startsBuiltIn ? remembered.merging(builtInForAll) { picked, _ in picked } : remembered)
    }

    /// Someone with no model yet starts with Apple's, where it covers the language: the first captions come
    /// without a download of hundreds of MB. The recommended model is a tap away, and stays the one offered to
    /// anyone who has downloaded a model.
    private var startsBuiltIn: Bool {
        !onServer && !SpeechModels.all.contains { !$0.isBuiltIn && app.transcriber.isDownloaded($0.id) }
    }
    /// As if it had been used for every language: the engine passes over a model that does not cover the one chosen.
    private var builtInForAll: [String: String] {
        Dictionary(uniqueKeysWithValues: TranscriptionLanguages.all.map { ($0.code, SpeechModels.appleSpeechID) })
    }
    /// Whether the first step is enough: nothing to download, so no model to weigh up.
    private var quickStart: Bool { startsBuiltIn && chosen.isBuiltIn && choice?.model != nil }

    var body: some View {
        NavigationStack {
            // Two steps in place of a pushed destination: the back arrow only flips the flag.
            Group {
                if showModels {
                    secondStep.transition(reduceMotion ? .opacity : .move(edge: .trailing))
                } else {
                    firstStep.transition(reduceMotion ? .opacity : .move(edge: .leading))
                }
            }
            .animation(.easeInOut(duration: 0.25), value: showModels)
            .hidesNavigationBar()
        }
        .background(Theme.background)
        .tint(Theme.accent)
        .presentationDetents([.large])
        .interactiveDismissDisabled(download != nil)
        .onDisappear { model.dismissTranscriptionFailure() }
        .sheet(isPresented: $connecting, onDismiss: { if app.serverConnection != nil { sourceChoice = true } }) {
            ConnectServerSheet().presentationBackground(Theme.background).presentationCornerRadius(24)
        }
        // The models offered here: the server's, or this device's (Apple's covers what this iOS has).
        .task(id: onServer) {
            models = []
            choice = nil
            if onServer {
                await loadServerModels()
                guard let serverModels else { return }
                // A server that fixes the model (hosted) still transcribes any language.
                let offered = serverModels.leanModels.map(\.choice)
                models = offered.isEmpty ? [.init(id: "", languages: nil, recommendedFor: nil)] : offered
            } else {
                let offered = await TranscriptionLanguages.choices()
                guard !Task.isCancelled else { return }
                models = offered
            }
        }
        // The engine answers for what is offered and what was picked; the language it starts at is kept.
        .task(id: request) {
            guard !models.isEmpty, let answer = try? await CaptionEngine.shared.transcriptionChoice(request) else { return }
            choice = answer
            if !answer.language.isEmpty { language = answer.language }
        }
        // The longest wait is loading the model: start it as soon as it is the one chosen, while the
        // language is picked.
        .task(id: "\(modelID) \(downloaded) \(onServer)") {
            if !onServer, downloaded { app.transcriber.preload(modelID) }
        }
        .onAppear {
            #if DEBUG
                if ProcessInfo.processInfo.environment["OC_MODEL_STEP"] != nil { showModels = true }
            #endif
        }
        .alert("Download \(chosen.megabytes) MB on a metered connection?", isPresented: $askAboutData) {
            Button("Cancel", role: .cancel) {}
            Button("Download") { start(allowMetered: true) }
        } message: {
            Text("You are on cellular or a hotspot. A Wi‑Fi connection would avoid using your data.")
        }
    }

    // MARK: First step: where, and the spoken language

    private var firstStep: some View {
        VStack(spacing: 0) {
            header
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(spacing: 16) {
                        if model.transcript != nil {
                            Label {
                                Text("This replaces the current captions, including your edits.")
                            } icon: {
                                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.accent)
                            }
                                .scaledFont(14, weight: .semibold)
                                .fixedSize(horizontal: false, vertical: true)
                                .card()
                        }
                        if model.isTranscribing {
                            Label("A transcription is already running.", systemImage: "hourglass")
                                .scaledFont(14, weight: .semibold).card()
                        }
                        if app.serverConnection != nil { sourceSection }
                        if onServer, let serverProblem {
                            Text(serverProblem).scaledFont(14).foregroundStyle(Theme.danger).card()
                        } else if onServer, serverModels == nil {
                            HStack(spacing: 10) {
                                Spinner().controlSize(.small)
                                Text("Asking \(app.serverConnection?.displayName ?? "the server")…")
                                    .scaledFont(14).foregroundStyle(Theme.textSecondary)
                            }
                            .card()
                        }
                        VStack(alignment: .leading, spacing: 10) {
                            SectionLabel("Spoken language")
                            languageSearch
                            languageList
                        }
                    }
                    .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 24)
                    // Exactly the scroll view's width, so nothing inside can make it drift sideways.
                    .containerRelativeFrame(.horizontal)
                }
                .clipped()
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.hidden)
                // The list opens on the chosen language, far down it.
                .task(id: choice == nil) { proxy.scrollTo(language, anchor: .center) }
            }
            if quickStart {
                footer(VStack(spacing: 8) {
                    Button("Transcribe") { start(allowMetered: false) }
                        .buttonStyle(PrimaryButtonStyle())
                    Button("Choose another model") { showModels = true }
                        .buttonStyle(SecondaryButtonStyle())
                        .accessibilityIdentifier("model-step")
                }
                // The engine's answer is for the language on screen, not the one before it.
                .disabled(busy || choice?.language != language), note: builtInNote)
            } else {
                footer(Button("Next") { showModels = true }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("model-step")
                    .disabled(model.isTranscribing || choice?.models.isEmpty != false))
            }
        }
        .background(Theme.background)
    }

    /// What starting with Apple's model gives up, when another is recommended for the language.
    private var builtInNote: LocalizedStringKey? {
        guard let id = choice?.recommended, id != modelID, let better = SpeechModels.model(id) else { return nil }
        return "Uses Apple's built-in speech model. \(better.label) is usually more accurate, after a download of \(better.megabytes) MB."
    }

    private var languageSearch: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.textSecondary)
            TextField("Search languages", text: $search)
                .noAutocapitalization().autocorrectionDisabled()
            if !search.isEmpty {
                Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .foregroundStyle(Theme.textSecondary).accessibilityLabel("Clear")
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(Theme.surface, in: .rect(cornerRadius: Theme.radius))
        .overlay(RoundedRectangle(cornerRadius: Theme.radius).stroke(Theme.stroke, lineWidth: 1))
    }

    /// The engine's languages, labelled in the device's language, narrowed by the search.
    private var shownLanguages: [(TranscriptionChoice.Language, String)] {
        let labels = Dictionary(TranscriptionLanguages.all.map { ($0.code, $0.label) }, uniquingKeysWith: { a, _ in a })
        let all = (choice?.languages ?? []).map { ($0, labels[$0.code] ?? $0.code) }
        return search.isEmpty ? all : all.filter { $0.1.range(of: search, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }

    private var languageList: some View {
        let rows = shownLanguages
        return LazyVStack(spacing: 0) {
            ForEach(rows, id: \.0.code) { option, label in
                if option.code != rows.first?.0.code {
                    Rectangle().fill(Theme.stroke).frame(height: 1).padding(.leading, 16)
                }
                languageRow(code: option.code, flag: option.flag, label: label)
            }
        }
        .listCard()
    }

    private func languageRow(code: String, flag: String, label: String) -> some View {
        let selected = code == language
        return Button {
            language = code
            pickedModel = nil
        } label: {
            HStack(spacing: 14) {
                Text(flag).scaledFont(26)
                Text(label).scaledFont(16, weight: .semibold)
                Spacer(minLength: 8)
                if selected { Image(systemName: "checkmark").foregroundStyle(Theme.accent).fontWeight(.bold) }
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? Theme.accent.opacity(0.14) : .clear)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .id(code)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Second step: a model that covers it

    private var secondStep: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button { showModels = false } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(CircleButtonStyle())
                    .accessibilityLabel("Back")
                    .accessibilityIdentifier("model-back")
                    .disabled(busy)
                Text("Model").scaledFont(24, weight: .heavy)
                Spacer()
            }
            .padding(.horizontal, 18).padding(.top, 22).padding(.bottom, 10)
            ScrollView(.vertical) {
                VStack(spacing: 16) {
                    if let download { downloadCard(download.model, download.fraction) }
                    if let failure {
                        Text(failure).scaledFont(14).foregroundStyle(Theme.danger).card()
                    }
                    if !onServer, app.transcriber.stoppedLastTime == modelID {
                        // iOS closes an app that runs out of memory, and nothing else says so.
                        Text("OpenCaptions closed while this model was working, last time. If it happens again, choose Whisper Small: it needs the least memory.")
                            .scaledFont(14).foregroundStyle(Theme.danger).card()
                    }
                    modelSection
                }
                .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 24)
                .containerRelativeFrame(.horizontal)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            footer(VStack(spacing: 8) {
                Button(downloaded ? (onServer ? "Transcribe on \(app.serverConnection?.displayName ?? "the server")" : "Transcribe") : "Download and transcribe") {
                    start(allowMetered: false)
                }
                .buttonStyle(PrimaryButtonStyle())
                Button("Use a subtitles file", systemImage: "captions.bubble") { pickingSubtitles = true }
                    .buttonStyle(SecondaryButtonStyle())
            }
            .disabled(busy || choice?.model == nil))
            .fileImporter(isPresented: $pickingSubtitles, allowedContentTypes: Self.subtitleTypes) { result in
                if case .success(let url) = result { Task { await importSubtitles(url) } }
            }
        }
        .background(Theme.background)
        .navigationBarBackButtonHidden()
        .hidesNavigationBar()
        .interactiveDismissDisabled(busy)
    }

    /// The download is the first thing on the screen while it runs: it is what everything waits for. At the
    /// end the bytes are all here and the files are being put in place, which has no fraction to show.
    private func downloadCard(_ model: SpeechModel, _ fraction: Double) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Downloading the model").scaledFont(15, weight: .bold)
                    Text(model.label).scaledFont(13).foregroundStyle(Theme.textSecondary)
                }
                Spacer(minLength: 12)
                Button("Cancel", action: cancelDownload)
                    .scaledFont(13, weight: .bold).foregroundStyle(Theme.danger)
            }
            if fraction >= 0.99 {
                HStack(spacing: 10) {
                    Spinner().controlSize(.small)
                    Text("Finishing up…").scaledFont(13).foregroundStyle(Theme.textSecondary)
                }
            } else {
                ProgressBar(value: fraction)
                Text("\(Int(fraction * 100))% of \(model.megabytes) MB")
                    .scaledFont(13).monospacedDigit().foregroundStyle(Theme.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    // MARK: Pieces

    private var header: some View {
        HStack {
            Text("Transcribe").scaledFont(24, weight: .heavy)
            Spacer()
            Button { dismiss() } label: { Image(systemName: "xmark") }
                .buttonStyle(CircleButtonStyle())
                .accessibilityLabel("Close")
        }
        .padding(.horizontal, 18)
        .padding(.top, 22)
        .padding(.bottom, 10)
    }

    /// Phone or server for this transcription only (Settings holds the standing choice).
    private var sourceSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Transcribe on")
            SourcePicker(useServer: Binding(get: { onServer }, set: { choice in
                // With no server connected, choosing one means connecting it, here and now.
                if choice, app.serverConnection == nil { connecting = true } else { sourceChoice = choice }
            }))
            if sourceChoice != nil, sourceChoice != app.useServer {
                Text("Just this time. Settings keeps your usual choice.")
                    .scaledFont(12).foregroundStyle(Theme.textSecondary).padding(.horizontal, 4)
            }
        }
    }

    private func loadServerModels() async {
        guard onServer, let connection = app.serverConnection else { return }
        serverModels = nil
        serverProblem = nil
        do {
            serverModels = try await ServerTranscriber(connection: connection).capabilities()
        } catch {
            serverProblem = error.localizedDescription
        }
    }

    /// The models that cover the language, the recommended one marked: this device's, or the server's, with
    /// where the audio goes.
    private var modelSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(spacing: 0) {
                ForEach(Array((choice?.models ?? []).enumerated()), id: \.element) { index, id in
                    if index > 0 { Rectangle().fill(Theme.stroke).frame(height: 1).padding(.leading, 16) }
                    modelRow(id)
                }
            }
            .listCard()
            if onServer {
                Text("Only the audio is sent, to \(app.serverConnection?.url.host ?? "the server"), which deletes it when it is done.")
                    .scaledFont(12).foregroundStyle(Theme.textSecondary).padding(.horizontal, 4)
                Button("Change server") { connecting = true }.buttonStyle(PillButtonStyle())
            } else {
                Text(chosen.isBuiltIn
                    ? ThisDevice.builtInNote
                    : downloaded
                    ? "Downloaded. Transcription runs on this device."
                    : "Downloaded once (\(chosen.megabytes) MB), then runs on this device. Larger models are slower and more accurate, and the biggest need a recent device.")
                    .scaledFont(12).foregroundStyle(Theme.textSecondary).padding(.horizontal, 4)
            }
        }
    }

    /// The chosen model is the highlighted row (a soft wash), not a ticked box:
    /// there is exactly one, and it should not read as a list of options to tick.
    private func modelRow(_ id: String) -> some View {
        let selected = id == modelID
        let local = onServer ? nil : SpeechModels.model(id)
        let server = onServer ? serverModels?.leanModels.first { $0.id == id } : nil
        return Button {
            // Another model instead of the one on its way: that download is not wanted any more.
            if let download, download.model.id != id { cancelDownload() }
            pickedModel = id
            var models = remembered
            models[language] = id
            if let data = try? JSONEncoder().encode(models) { rememberedModels = String(decoding: data, as: UTF8.self) }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        if id.isEmpty {
                            Text("The server chooses the model.").scaledFont(16, weight: .semibold)
                        } else {
                            Text(local?.label ?? server?.label ?? id).scaledFont(16, weight: .semibold)
                        }
                        if id == choice?.recommended, choice?.models.count ?? 0 > 1 {
                            // The yellow button's colours: readable on the row, chosen or not.
                            Text("Recommended").scaledFont(11, weight: .bold).foregroundStyle(Theme.onAccent)
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(Theme.accent, in: .capsule)
                        }
                    }
                    if let local, let hint = Self.hint(local.id) {
                        Text(hint).scaledFont(12).foregroundStyle(Theme.textSecondary)
                    } else if let note = server?.note, !note.isEmpty {
                        Text(note).scaledFont(12).foregroundStyle(Theme.textSecondary)
                    }
                }
                Spacer(minLength: 8)
                if let local {
                    if !local.isBuiltIn, app.transcriber.isDownloaded(id) {
                        Image(systemName: "arrow.down.circle.fill").foregroundStyle(Theme.textSecondary)
                            .accessibilityLabel("Downloaded")
                    }
                    Group {
                        if local.isBuiltIn { Text("Built in") } else { Text("\(local.megabytes) MB") }
                    }
                    .scaledFont(13, weight: .medium).monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? Theme.accent.opacity(0.14) : .clear)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private static func hint(_ id: String) -> LocalizedStringKey? {
        switch id {
        case "small": "OpenAI's smaller, less precise model"
        case "large-v3-turbo": "OpenAI's default, bigger model"
        case SpeechModels.parakeetUltraID: "NVIDIA's default, bigger model"
        case SpeechModels.parakeetReduxID: "NVIDIA's smaller, less precise model"
        case SpeechModels.cohereNanoID: "Cohere's small, precise model"
        case SpeechModels.appleSpeechID: ThisDevice.appleSpeech
        default: nil
        }
    }

    private func footer(_ button: some View, note: LocalizedStringKey? = nil) -> some View {
        VStack(spacing: 8) {
            button
            Text(note ?? (onServer ? "Keep OpenCaptions open until the audio has been sent." : "Keep OpenCaptions open while it works."))
                .scaledFont(12).foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 18)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background(Theme.background.shadow(.drop(color: .black.opacity(0.5), radius: 12, y: -4)))
    }

    // MARK: Work

    /// SubRip and WebVTT, by their extensions where the system has no type for them.
    private static let subtitleTypes = ["srt", "vtt"].compactMap { UTType(filenameExtension: $0) }

    private func importSubtitles(_ url: URL) async {
        failure = nil
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            try await model.importSubtitles(try Data(contentsOf: url), language: language)
            dismiss()
        } catch {
            failure = String(localized: "No subtitles could be read from this file. Use an SRT or WebVTT file.")
        }
    }

    private func start(allowMetered: Bool) {
        downloadTask = Task { await begin(allowMetered: allowMetered) }
    }

    /// The screen is free at once; what is already here is kept, for the next time.
    private func cancelDownload() {
        if let download { Diagnostics.log("model download cancelled \(download.model.id) at \(Int(download.fraction * 100))%") }
        downloadTask?.cancel()
        downloadTask = nil
        download = nil
        KeepAwake.set(false)
    }

    private func begin(allowMetered: Bool) async {
        failure = nil
        if onServer {
            guard let server = app.serverTranscriber else { return }
            model.startTranscription(
                with: server, model: modelID,
                language: language)
            dismiss()
            return
        }
        if !downloaded {
            if !allowMetered, await NetworkCost.isExpensive() {
                askAboutData = true
                return
            }
            let wanted = chosen
            KeepAwake.set(true)
            download = (wanted, 0)
            let started = Date()
            Diagnostics.log("model download start \(wanted.id)")
            do {
                try await app.transcriber.download(wanted.id) { fraction in
                    // A report that was on its way when the download was cancelled is not the next one's.
                    Task { @MainActor in if download?.model.id == wanted.id { download?.fraction = fraction } }
                }
                guard !Task.isCancelled else { return }
                Diagnostics.log("model download done \(wanted.id) in \(Int(Date().timeIntervalSince(started)))s")
            } catch {
                guard !Task.isCancelled else { return }
                Diagnostics.log("model download failed \(wanted.id): \(error)")
                KeepAwake.set(false)
                download = nil
                failure = String(localized: "The model could not be downloaded: \(error.localizedDescription)")
                return
            }
            KeepAwake.set(false)
            download = nil
        }
        model.startTranscription(
            with: app.transcriber, model: modelID, language: language)
        dismiss()
    }
}

private extension View {
    /// A list's rows on one card.
    func listCard() -> some View {
        background(Theme.surface, in: .rect(cornerRadius: Theme.radius))
            .clipShape(.rect(cornerRadius: Theme.radius))
            .overlay(RoundedRectangle(cornerRadius: Theme.radius).stroke(Theme.stroke, lineWidth: 1))
    }
}
