import OpenCaptionsKit
import SwiftUI
import Translation

/// Translate captions: the same video with its captions in another language, as a project of its own, so
/// the original stays as it is. Apple's translation does the work on the device (a language it does not
/// have yet, the system offers to download), a sentence at a time, each keeping its place in the video.
struct TranslateSheet: View {
    let model: EditorModel
    /// Shows the project that was made.
    let open: (Project) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var languages: [Choice] = []
    @State private var target: String?
    @State private var configuration: TranslationSession.Configuration?
    @State private var phase = Phase.choosing
    @State private var failure: String?
    /// How many requests this run of the app has made. The system does nothing for a request equal to one it
    /// has had, on this screen or a later one, and once Apple's window is closed that is what asking again
    /// was: each is made unlike all the others.
    private static var requests = 0

    /// Whether the window that was closed has been followed up once (`answered`).
    @State private var checked = false

    private enum Phase {
        case choosing
        /// The language is not on this device, and Apple's window offers it. Once that is closed nothing says
        /// whether the download was started, so the screen does not claim it.
        case fetching
        /// It is on its way: asked again, the system answered at once and opened no window (`answered`).
        case downloading
        case translating
    }

    private struct Choice: Identifiable {
        let id: String
        let label: String
        /// Already on this device: it translates at once.
        let isHere: Bool
    }

    private var source: Locale.Language { Locale.Language(identifier: model.transcript?.language ?? "en") }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Translate captions").scaledFont(22, weight: .heavy)
            Text("Makes a copy of this project with its captions in another language. Check it before you post: the translation is automatic.")
                .scaledFont(13, weight: .medium).foregroundStyle(Theme.textSecondary)
            if phase == .fetching || phase == .downloading {
                waiting
            } else {
                ScrollView {
                    // Asking the system about every language takes it a moment.
                    if languages.isEmpty { Spinner().frame(maxWidth: .infinity).padding(.top, 80) }
                    LazyVStack(spacing: 8) {
                        ForEach(languages) { row($0) }
                    }
                }
                .disabled(phase == .translating)
            }
            if let failure {
                Text(failure).scaledFont(13, weight: .medium).foregroundStyle(Theme.danger)
            }
            HStack(spacing: 10) {
                switch phase {
                case .downloading:
                    Button("Close") { dismiss() }.buttonStyle(SecondaryButtonStyle())
                case .fetching:
                    Button("Cancel") { dismiss() }.buttonStyle(SecondaryButtonStyle())
                    Button("Download", action: request).buttonStyle(PrimaryButtonStyle())
                case .choosing, .translating:
                    Button("Cancel") { dismiss() }.buttonStyle(SecondaryButtonStyle())
                    Button(action: start) {
                        if phase == .translating { Spinner() } else { Text("Translate") }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(target == nil || phase != .choosing)
                }
            }
        }
        .padding(.horizontal, 18).padding(.top, 24).padding(.bottom, 12)
        .frame(minHeight: 420)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .tint(Theme.accent)
        .task { languages = await Self.languages(from: source) }
        .background { session }
        // Until the language is here, whatever became of Apple's window.
        .task(id: isWaiting) {
            guard isWaiting, let pair else { return }
            let began = Date()
            Diagnostics.log("translation: waiting for \(pair.target.minimalIdentifier)")
            while !Task.isCancelled, isWaiting {
                if await Self.isHere(pair) {
                    Diagnostics.log("translation: \(pair.target.minimalIdentifier) here after \(Int(Date().timeIntervalSince(began))) s")
                    // Apple's window, if it is still open, hands over by itself.
                    try? await Task.sleep(for: .seconds(1.5))
                    if !Task.isCancelled, isWaiting { request() }
                    return
                }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    /// The language is the one chosen until it is here or the screen is closed: Apple's download is for it.
    private var waiting: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 0)
            if phase == .downloading {
                Spinner().controlSize(.large).frame(height: 44)
            } else {
                Image(systemName: "arrow.down.circle").scaledFont(40, weight: .semibold).foregroundStyle(Theme.textSecondary)
            }
            Text(languages.first { $0.id == target }?.label ?? "").scaledFont(20, weight: .heavy)
            Group {
                if phase == .downloading {
                    Text("Apple is downloading this language, which can take several minutes. Keep this open and the translation starts by itself, or come back later.")
                } else {
                    Text("This language is not on your device yet. Download it in Apple's window, which can take several minutes. The translation starts by itself as soon as it is here.")
                }
            }
            .scaledFont(14, weight: .medium).foregroundStyle(Theme.textSecondary)
            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity).padding(.horizontal, 12)
    }

    /// Where the system hands over a session, which stays here: only text crosses to and from the screen.
    private var session: some View {
        Color.clear.translationTask(configuration) { @Sendable [texts = model.transcript?.segments.map(\.text) ?? []] session in
            guard let pair = await pair else { return }
            do {
                if await !Self.isHere(pair) {
                    await fetch()
                    let asked = Date()
                    // A request left open keeps the next one from being heard.
                    try await withTaskCancellationHandler {
                        try await session.prepareTranslation()
                    } onCancel: { [ended = Ended(session)] in ended.end() }
                    guard !Task.isCancelled else { return }
                    guard await Self.isHere(pair) else { return await answered(after: Date().timeIntervalSince(asked)) }
                }
                guard !Task.isCancelled else { return }
                await translating()
                await finish(.success(try await Self.translate(texts, with: session)))
            } catch {
                // This session was replaced, or its screen closed: not this one's to report.
                guard !Task.isCancelled else { return }
                guard await phase == .translating else {
                    Diagnostics.log("translation: Apple's window ended with: \(error)")
                    return
                }
                await finish(.failure(error))
            }
        }
    }

    private func row(_ choice: Choice) -> some View {
        Button { choose(choice.id) } label: {
            HStack {
                Text(choice.label).scaledFont(16, weight: .semibold)
                Spacer()
                if choice.isHere {
                    Image(systemName: "arrow.down.circle.fill").foregroundStyle(Theme.textSecondary)
                        .accessibilityLabel("Downloaded")
                }
                if target == choice.id { Image(systemName: "checkmark").foregroundStyle(Theme.textPrimary).fontWeight(.bold) }
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .background(target == choice.id ? Theme.accent.opacity(0.3) : .clear, in: .rect(cornerRadius: 12))
            .background(Theme.raised, in: .rect(cornerRadius: 12))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(target == choice.id ? .isSelected : [])
    }

    private struct Pair: Sendable {
        let source: Locale.Language
        let target: Locale.Language
    }
    private var pair: Pair? { target.map { Pair(source: source, target: Locale.Language(identifier: $0)) } }

    /// Whether this device has both languages.
    private nonisolated static func isHere(_ pair: Pair) async -> Bool {
        await LanguageAvailability().status(from: pair.source, to: pair.target) == .installed
    }

    private func choose(_ id: String) {
        guard phase == .choosing else { return }
        target = id
        failure = nil
    }

    private func start() {
        failure = nil
        checked = false
        request()
    }

    /// Asks the system for a session, with Apple's window if the language is missing.
    private func request() {
        guard let pair else { return }
        var next = TranslationSession.Configuration(source: pair.source, target: pair.target)
        Self.requests += 1
        for _ in 0..<Self.requests { next.invalidate() }
        Diagnostics.log("translation: request \(Self.requests) for \(pair.target.minimalIdentifier)")
        configuration = next
    }

    private var isWaiting: Bool { phase == .fetching || phase == .downloading }

    private func fetch() { if phase != .downloading { phase = .fetching } }

    /// The system is done with a request and the language is not here. After Apple's window, which nobody closes
    /// in under a second, that is the window closed. At once, there was no window: the language is already on
    /// its way, and that is all the system ever says about it.
    private func answered(after seconds: TimeInterval) {
        guard isWaiting else { return }
        Diagnostics.log(String(format: "translation: answered after %.1f s, not here", seconds))
        if seconds < 1 {
            phase = .downloading
        } else {
            phase = .fetching
            // Open long enough to have started the download: asked once more, the system says so at once. If it
            // was not started, its window comes back this one time.
            if seconds > 4, !checked {
                checked = true
                request()
            }
        }
    }
    private func translating() { phase = .translating }

    /// Each text in the session's language, in the same order.
    private nonisolated static func translate(_ texts: [String], with session: TranslationSession) async throws -> [String] {
        let requests = texts.enumerated().map {
            TranslationSession.Request(sourceText: $0.element, clientIdentifier: String($0.offset))
        }
        var lines = Array(repeating: "", count: texts.count)
        for answer in try await session.translations(from: requests) {
            if let at = answer.clientIdentifier.flatMap(Int.init), lines.indices.contains(at) {
                lines[at] = answer.targetText
            }
        }
        return lines
    }

    private func finish(_ answer: Result<[String], any Error>) async {
        configuration = nil
        guard let target else { return }
        do {
            let project = try await model.translated(
                answer.get(), to: target, name: Self.name(of: target), replacing: Set(languages.map { Self.name(of: $0.id) }))
            // Still at work until it is gone: the button must not come back to life on its way out.
            dismiss()
            open(project)
            return
        } catch is CancellationError {
            // Closed, or the download was refused: nothing was made, and nothing needs saying.
        } catch {
            Diagnostics.log("translation to \(target) failed: \(error)")
            failure = error.localizedDescription
        }
        phase = .choosing
    }

    private nonisolated static func name(of language: String) -> String {
        Locale.current.localizedString(forIdentifier: language) ?? language
    }

    /// What Apple can translate `source` into on this device, by the name it has here. A language's
    /// regions are one choice, but for Portuguese and Chinese, written differently by region.
    private nonisolated static func languages(from source: Locale.Language) async -> [Choice] {
        let availability = LanguageAvailability()
        var choices: [Choice] = []
        for language in await availability.supportedLanguages {
            let id = language.minimalIdentifier
            guard !id.contains("-") || ["pt-PT", "zh-TW"].contains(id),
                await availability.status(from: source, to: language) != .unsupported
            else { continue }
            let shown = ["zh": "zh-Hans", "zh-TW": "zh-Hant"][id] ?? id
            // Asked as the translation will ask it: Apple's own form of a language has a region, which can have
            // another answer.
            let status = await availability.status(from: source, to: Locale.Language(identifier: shown))
            choices.append(Choice(id: shown, label: name(of: shown).capitalizedAtStart, isHere: status == .installed))
        }
        return choices.sorted { $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending }
    }
}

/// A session to be stopped from wherever its task is cancelled, which is all this does with it.
private struct Ended: @unchecked Sendable {
    let session: TranslationSession
    init(_ session: TranslationSession) { self.session = session }
    func end() { if #available(iOS 26.0, macOS 26.0, *) { session.cancel() } }
}

private extension String {
    /// A name at the start of a line: "Chinois simplifié", where the system writes "chinois simplifié".
    var capitalizedAtStart: String { prefix(1).localizedUppercase + dropFirst() }
}
