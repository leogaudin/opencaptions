import OpenCaptionsKit
import SwiftUI

struct EditorView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    /// Owned by the app, not this screen: leaving for the project list must not end a
    /// transcription or drop an unsaved edit.
    let model: EditorModel
    /// Back to the project list. Not `@Environment(\.dismiss)`: once the app took videos from outside, reading
    /// it here re-rendered this screen without end on iOS 26.7 (never on the iOS 27 simulator), which froze
    /// the app with nothing to tap.
    let close: () -> Void
    /// Shows another project in this one's place: the copy a translation makes.
    let open: (Project) -> Void
    @State private var playback = Playback()
    @State private var showTranscribe = false
    @State private var showSaveOptions = false
    @State private var showStyle = false
    @State private var fullScreen = false
    @State private var edit: WordEdit?
    @State private var exporter: ExportController?
    @State private var showExport = false
    @State private var showReplace = false
    @State private var showTranslate = false
    @State private var showPro = false
    /// Pro was asked about over the style sheet, which has to go first: a screen shows one sheet at a time.
    @State private var proAfterStyle = false
    /// Whether the preview shades where the short-video apps put their buttons; kept between launches.
    @AppStorage("showSafeZones") private var showSafeZones = false
    private static let safeZones = SafeZones.builtin()
    @FocusState private var keyboardFocus: Bool

    /// What the style sheet rests at: low enough to leave the caption (low in the frame) in view.
    private static let styleDetent = PresentationDetent.fraction(0.3)
    private static let styleDetentTall = PresentationDetent.fraction(0.55)

    private struct WordEdit: Identifiable {
        let index: Int
        var text: String
        /// Whether it was marked to stand out, and whether it will be.
        let wasEmphasized: Bool
        var emphasis: Bool
        var id: Int { index }

        init(index: Int, word: Word?) {
            self.index = index
            text = word?.text ?? ""
            wasEmphasized = word?.emphasis ?? false
            emphasis = wasEmphasized
        }
    }

    var body: some View {
        GeometryReader { geo in
            // A tablet or a phone on its side keeps the style controls beside the video. A
            // phone upright gives the video the screen, with only the timeline under it;
            // the style controls come up over it as a sheet.
            let wide = geo.size.width > 700 || geo.size.width > geo.size.height
            VStack(spacing: 0) {
                // Full screen leaves the picture and its timeline: no bar above, no style beside.
                if !fullScreen { topBar(showsStyleButton: !wide) }
                if wide {
                    HStack(spacing: 0) {
                        preview.frame(maxWidth: .infinity, maxHeight: .infinity)
                        if !fullScreen { style.frame(width: 340).background(Theme.background) }
                    }
                    timelinePanel
                } else {
                    preview.frame(maxHeight: .infinity)
                    timelinePanel
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
        }
        .background(Theme.background.ignoresSafeArea())
        .hidesNavigationBar()
        .hidesTabBar()
        .hidesStatusBar(fullScreen)
        // What the Mac's menus can do here, and the Space bar (when no text field is taking the typing).
        .focusedSceneValue(\.exportVideo, MenuAction { showSaveOptions = true })
        .focusedSceneValue(\.togglePlayback, MenuAction { playback.toggle() })
        .focusedSceneValue(\.replaceWords, model.transcript == nil || model.isTranscribing ? nil : MenuAction { showReplace = true })
        .focusable()
        .focused($keyboardFocus)
        .focusEffectDisabled()
        .onKeyPress(.space) {
            guard edit == nil else { return .ignored }
            playback.toggle()
            return .handled
        }
        .onAppear { keyboardFocus = true }
        .overlay(alignment: .top) { progress }
        .overlay { wordEditor }
        .sheet(isPresented: $showTranscribe) {
            TranscribeSheet(model: model).presentationBackground(Theme.background).presentationCornerRadius(24)
        }
        .sheet(isPresented: $showReplace) {
            ReplaceWordsSheet(model: model).presentationBackground(Theme.background).presentationCornerRadius(24)
        }
        .sheet(isPresented: $showTranslate) {
            TranslateSheet(model: model, open: open).presentationBackground(Theme.background).presentationCornerRadius(24)
        }
        .sheet(isPresented: $showPro) { ProSheet() }
        .sheet(isPresented: $showStyle, onDismiss: {
            if proAfterStyle { showPro = true }
            proAfterStyle = false
        }) {
            VStack(spacing: 0) {
                HStack {
                    Text("Style").scaledFont(20, weight: .heavy)
                    Spacer()
                    Button("Done") { showStyle = false }.buttonStyle(PillButtonStyle(prominent: true))
                }
                .padding(.horizontal, 18)
                .padding(.top, 20)
                .padding(.bottom, 4)
                style
            }
            .presentationBackground(Theme.background)
            .presentationCornerRadius(24)
            // The video stays live behind it at the low detent, to see a change as it is made, and
            // the sheet does not go higher than the middle of the screen: the video stays in view.
            .presentationDetents([Self.styleDetent, Self.styleDetentTall])
            .presentationBackgroundInteraction(.enabled(upThrough: Self.styleDetentTall))
        }
        .sheet(isPresented: $showSaveOptions) {
            SaveOptionsSheet(
                project: model.project,
                subtitles: { [model] format in try await model.subtitleFile(format) },
                save: { options in
                    showSaveOptions = false
                    Task { await saveVideo(options) }
                },
                cancel: { showSaveOptions = false }
            )
            .presentationBackground(Theme.surface).presentationCornerRadius(24)
        }
        .sheet(isPresented: $showExport) {
            if let exporter {
                ExportSheet(controller: exporter, suggestedName: model.project.title).presentationBackground(Theme.surface).presentationCornerRadius(24)
            }
        }
        // A failure is shown until it is read, not for a moment in a banner.
        .alert(
            "Transcription failed",
            isPresented: Binding(
                get: { if case .failed = model.transcription { true } else { false } },
                set: { if !$0 { model.dismissTranscriptionFailure() } })
        ) {
            Button("OK") {}
        } message: {
            if case .failed(let reason) = model.transcription { Text(reason) }
        }
        .task {
            if let source = app.store.sourceURL(for: model.project.id) { playback.load(source) }
            #if DEBUG
                if let at = ProcessInfo.processInfo.environment["OC_SEEK"].flatMap(Double.init) {
                    try? await Task.sleep(for: .milliseconds(600))
                    playback.seek(to: at)
                }
            #endif
            #if DEBUG
                if ProcessInfo.processInfo.environment["OC_SHOW_STYLE"] != nil { showStyle = true }
                if ProcessInfo.processInfo.environment["OC_SHOW_TRANSCRIBE"] != nil { showTranscribe = true }
                if ProcessInfo.processInfo.environment["OC_SHOW_TRANSLATE"] != nil { showTranslate = true }
                if ProcessInfo.processInfo.environment["OC_SHOW_SAVE"] != nil { showSaveOptions = true }
                if ProcessInfo.processInfo.environment["OC_EDIT_WORD"] != nil {
                    edit = WordEdit(index: 1, word: model.transcript?.words[safe: 1])
                }
            #endif
            if model.transcript == nil && !model.isTranscribing { showTranscribe = true }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { Task { await model.flush() } }
            // The system takes the hardware encoder from an app that leaves the screen, which ends a
            // save abruptly. Stopping it ourselves leaves a clear message instead of a dead app.
            if phase == .background {
                exporter?.interrupt(String(localized: "The save stopped because OpenCaptions left the screen. Keep it open while it saves, then try again."))
            }
        }
        // A transcription needs the app in the foreground: the speech models do not run in the background.
        .onChange(of: model.isTranscribing) { _, busy in
            KeepAwake.set(busy)
        }
        .onChange(of: exporter?.isRunning) { _, busy in
            KeepAwake.set(busy == true)
        }
        .onDisappear {
            playback.pause()
            // A transcription carries on after the user leaves, and still needs the screen on.
            KeepAwake.set(model.isTranscribing)
            Task { await model.flush() }
        }
    }

    /// Saves what is on screen: pending edits land first, and the preview lets go of the
    /// engine while the export uses it.
    private func saveVideo(_ chosen: ExportOptions) async {
        guard !app.entitlements.locks(styleOf: model.project) else {
            offerPro()
            return
        }
        // Whatever the screen allowed, what is saved is within this tier.
        let options = app.entitlements.limit(chosen, for: model.project)
        guard let source = app.store.sourceURL(for: model.project.id) else { return }
        await model.flush()
        playback.pause()
        // A speech model held in memory is a gigabyte the export's frames may need: the export starts
        // once it is gone, not while it is still being let go.
        await app.transcriber.releaseModels()
        // Exports are named by content hash in the project's own folder, outside backups.
        guard let directory = try? app.store.rendersDirectory(for: model.project.id) else { return }
        let controller = ExportController(run: { [fonts = app.fontCache] project, source, progress in
            try await CaptionExporter(fonts: fonts).export(
                project: project, source: source, in: directory, options: options, progress: progress)
        })
        exporter = controller
        controller.start(project: model.project, source: source)
        showExport = true
    }

    private var ratio: Double {
        Double(model.project.videoWidth ?? 9) / Double(max(1, model.project.videoHeight ?? 16))
    }

    private var preview: some View {
        ZStack {
            Color.black
            PreviewView(
                playback: playback, project: model.project, fonts: app.fontCache, ratio: ratio,
                suspended: exporter?.isRunning == true, watermark: app.entitlements.watermark,
                onTogglePlay: { playback.toggle() },
                onMark: offerPro,
                onAdjust: { position, size in model.adjustCaption(position: position, fontSize: size) },
                onEditWord: { index in
                    playback.pause()
                    edit = WordEdit(index: index, word: model.transcript?.words[safe: index])
                }
            )
            // The picture is the video's: a right-to-left language does not mirror it, or the drags on it.
            .environment(\.layoutDirection, .leftToRight)
            if showSafeZones {
                SafeZonesOverlay(zones: Self.safeZones.zones(forRatio: ratio), ratio: ratio)
                    .allowsHitTesting(false)
                    .environment(\.layoutDirection, .leftToRight)
            }
        }
        .overlay(alignment: .topLeading) {
            if !fullScreen, app.entitlements.locks(styleOf: model.project) { tryingPro }
        }
        .overlay(alignment: .topTrailing) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { fullScreen.toggle() }
            } label: {
                Image(systemName: fullScreen
                    ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
            }
            .buttonStyle(CircleButtonStyle())
            .padding(10)
            .accessibilityLabel(fullScreen ? Text("Exit full screen") : Text("Full screen"))
        }
        #if DEBUG
            // What the UI tests read: the caption's size and place, as an invisible label.
            .overlay(alignment: .topLeading) {
                let style = model.project.styleConfig
                Text("size=\(style.fontSize) x=\(Int((style.positionX * 100).rounded())) y=\(Int((style.positionY * 100).rounded()))")
                    .scaledFont(4).opacity(0.02).allowsHitTesting(false)
                    .accessibilityIdentifier("debug-style")
            }
        #endif
    }

    /// Said on the video while a Pro style is tried, so that saving holds no surprise.
    private var tryingPro: some View {
        Button(action: offerPro) {
            HStack(spacing: 7) {
                ProBadge()
                Text("Trying a Pro style").scaledFont(13, weight: .semibold).foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 12).frame(height: 40)
            .background(.black.opacity(0.65), in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .padding(10)
        // Clear of the full screen button.
        .padding(.trailing, 60)
    }

    private func offerPro() {
        playback.pause()
        if showStyle {
            proAfterStyle = true
            showStyle = false
        } else {
            showPro = true
        }
    }

    /// The timeline sits on a flat dark panel, set off by a hairline, that runs down under the home
    /// indicator. It has no rounded corners: they would show the video's black sides behind them.
    private var timelinePanel: some View {
        // As tall as its content: the preview takes whatever is left, and the panel leaves no gap under it.
        CaptionTimeline(model: model, playback: playback, compact: fullScreen)
            // Time runs left to right in every language, as in Apple's own players.
            .environment(\.layoutDirection, .leftToRight)
            .fixedSize(horizontal: false, vertical: true)
            .background {
                Theme.surface
                    .overlay(alignment: .top) { Theme.stroke.frame(height: 1) }
                    .ignoresSafeArea(edges: .bottom)
            }
    }

    private func topBar(showsStyleButton: Bool) -> some View {
        HStack(spacing: 10) {
            Button(action: close) { Image(systemName: "chevron.left") }
                .buttonStyle(CircleButtonStyle())
                .accessibilityLabel("Back")
            VStack(alignment: .leading, spacing: 1) {
                Text(model.project.title).scaledFont(15, weight: .semibold).lineLimit(1)
                SaveLabel(state: model.saveState)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if showsStyleButton {
                Button { showStyle = true } label: { Image(systemName: "paintbrush.pointed.fill") }
                    .buttonStyle(CircleButtonStyle())
                    .disabled(model.transcript == nil)
                    .accessibilityLabel("Style")
            }
            Menu {
                Button(model.transcript == nil ? "Transcribe" : "Re-transcribe", systemImage: "waveform") {
                    showTranscribe = true
                }
                .disabled(model.isTranscribing || exporter?.isRunning == true)
                Button("Replace words", systemImage: "text.magnifyingglass") { showReplace = true }
                    .disabled(model.transcript == nil || model.isTranscribing)
                Button("Emphasize key words", systemImage: "textformat.size") { model.emphasizeKeyWords() }
                    .disabled(model.transcript == nil || model.isTranscribing)
                Button("Translate captions", systemImage: "translate") { showTranslate = true }
                    .disabled(model.transcript?.segments.isEmpty != false || model.isTranscribing)
                if !Self.safeZones.zones(forRatio: ratio).isEmpty {
                    Toggle(
                        "Show what the apps cover", systemImage: "iphone",
                        isOn: $showSafeZones)
                }
            } label: {
                Image(systemName: "ellipsis")
            }
            .buttonStyle(CircleButtonStyle())
            .accessibilityLabel("More")
            // An icon, not a word: "Save" is long in some languages and must not wrap.
            Button { showSaveOptions = true } label: { Image(systemName: "square.and.arrow.down") }
                .buttonStyle(CircleButtonStyle(prominent: true))
                .accessibilityLabel("Save")
                .disabled(model.transcript == nil || model.isTranscribing || exporter?.isRunning == true)
                .opacity(model.transcript == nil || model.isTranscribing ? 0.4 : 1)
        }
        .padding(.horizontal, 14)
        .roomForWindowButtons()
        .padding(.vertical, 8)
    }
    private var style: some View { StylePanel(model: model, presets: app.presets) }

    /// Editing a word: a card with a field that takes no spaces (a word is one word), over the
    /// preview. Saving an empty field deletes the word.
    @ViewBuilder
    private var wordEditor: some View {
        if let target = edit {
            WordEditCard(
                text: Binding(get: { edit?.text ?? target.text }, set: { edit?.text = $0 }),
                emphasis: Binding(get: { edit?.emphasis ?? target.emphasis }, set: { edit?.emphasis = $0 }),
                save: {
                    let done = edit ?? target
                    model.setWord(index: done.index, text: done.text)
                    // An emptied word is deleted, with nothing left to mark.
                    if !done.text.trimmingCharacters(in: .whitespaces).isEmpty, done.emphasis != done.wasEmphasized {
                        model.emphasize(index: done.index, on: done.emphasis)
                    }
                    edit = nil
                },
                cancel: { edit = nil })
            .transition(.opacity)
        }
    }

    @ViewBuilder
    private var progress: some View {
        if case .running(let fraction, let message) = model.transcription {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    // A short clip is a single step, so there is no fraction to show until it
                    // ends: a spinner, with the words as they are decoded, beats a stuck 0%.
                    if fraction > 0 {
                        Text("\(Int(fraction * 100))%").scaledFont(20, weight: .heavy).monospacedDigit()
                            .foregroundStyle(Theme.textPrimary)
                    } else {
                        Spinner()
                    }
                    Text(message).scaledFont(14, weight: .semibold)
                    Spacer(minLength: 0)
                }
                if fraction > 0 { ProgressBar(value: fraction) }
                HStack {
                    Text("Keep OpenCaptions open until this finishes.")
                        .scaledFont(12).foregroundStyle(Theme.textSecondary)
                    Spacer()
                    Button("Cancel") { model.cancelTranscription() }
                        .scaledFont(13, weight: .bold).foregroundStyle(Theme.danger)
                }
            }
            .padding(14)
            .background(Theme.raised.opacity(0.97), in: .rect(cornerRadius: Theme.radius))
            .overlay(RoundedRectangle(cornerRadius: Theme.radius).stroke(Theme.stroke, lineWidth: 1))
            .shadow(color: .black.opacity(0.4), radius: 16, y: 6)
            .padding(.horizontal, 14)
            .padding(.top, 62)
        }
    }
}

private struct WordEditCard: View {
    @Binding var text: String
    @Binding var emphasis: Bool
    let save: () -> Void
    let cancel: () -> Void
    @FocusState private var focused: Bool
    @State private var selection: TextSelection?

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.opacity(0.5).ignoresSafeArea().onTapGesture(perform: cancel)
            VStack(alignment: .leading, spacing: 14) {
                Text("Edit word").scaledFont(18, weight: .heavy)
                TextField("Word", text: $text, selection: $selection)
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit(save)
                    .noAutocapitalization()
                    .autocorrectionDisabled()
                    .scaledFont(22, weight: .bold)
                    .padding(.horizontal, 14).padding(.vertical, 12)
                    .background(Theme.raised, in: .rect(cornerRadius: 12))
                Text("Clear it to delete the word.")
                    .scaledFont(12).foregroundStyle(Theme.textSecondary)
                Toggle(isOn: $emphasis) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Emphasize").scaledFont(15, weight: .semibold)
                        Text("Set larger than the rest of the line.")
                            .scaledFont(12).foregroundStyle(Theme.textSecondary)
                    }
                }
                .tint(Theme.accent)
                .accessibilityIdentifier("word-emphasis")
                HStack(spacing: 10) {
                    Button("Cancel", action: cancel).buttonStyle(SecondaryButtonStyle())
                    Button(text.isEmpty ? "Delete" : "Save", action: save).buttonStyle(PrimaryButtonStyle())
                }
            }
            .card()
            .padding(.horizontal, 18)
            .padding(.top, 76)
        }
        .onAppear {
            // The keyboard opens with the word selected, so typing replaces it.
            focused = true
            Task {
                try? await Task.sleep(for: .milliseconds(80))
                selection = TextSelection(range: text.startIndex..<text.endIndex)
            }
        }
    }
}

private struct SaveLabel: View {
    let state: SaveState

    var body: some View {
        switch state {
        case .idle: EmptyView()
        case .saving: Text("Saving…").scaledFont(11).foregroundStyle(Theme.textSecondary)
        case .saved: Label("Saved", systemImage: "checkmark").scaledFont(11).foregroundStyle(Theme.textSecondary)
        case .failed(let reason): Text("Save failed: \(reason)").scaledFont(11).foregroundStyle(Theme.danger)
        }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

/// Where Reels, TikTok and Shorts put their own buttons, shaded over the video as the preview fits it
/// (in the middle of the room, as large as it goes).
private struct SafeZonesOverlay: View {
    let zones: [SafeZones.Zone]
    let ratio: Double

    var body: some View {
        GeometryReader { geo in
            let room = geo.size
            let size = room.width / max(room.height, 1) > ratio
                ? CGSize(width: room.height * ratio, height: room.height)
                : CGSize(width: room.width, height: room.width / ratio)
            let origin = CGPoint(x: (room.width - size.width) / 2, y: (room.height - size.height) / 2)
            ForEach(zones, id: \.name) { z in
                Rectangle()
                    .fill(.white.opacity(0.16))
                    .overlay(Rectangle().strokeBorder(.white.opacity(0.45), lineWidth: 1))
                    .frame(width: z.w * size.width, height: z.h * size.height)
                    .position(
                        x: origin.x + (z.x + z.w / 2) * size.width,
                        y: origin.y + (z.y + z.h / 2) * size.height)
            }
        }
        .accessibilityHidden(true)
    }
}
