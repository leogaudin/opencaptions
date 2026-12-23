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

    private enum Phase {
        case choosing
        /// Apple is fetching the language, in its own window or, once that is closed, behind ours.
        case fetching
        case translating
    }

    private struct Choice: Identifiable {
        let id: String
        let label: String
    }

    private var source: Locale.Language { Locale.Language(identifier: model.transcript?.language ?? "en") }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Translate captions").scaledFont(22, weight: .heavy)
            Text("Makes a copy of this project with its captions in another language. Check it before you post: the translation is automatic.")
                .scaledFont(13, weight: .medium).foregroundStyle(Theme.textSecondary)
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(languages) { row($0) }
                }
            }
            .disabled(phase == .translating)
            if phase == .fetching {
                HStack(alignment: .top, spacing: 10) {
                    Spinner().controlSize(.small)
                    Text("Apple is downloading the language, which can take several minutes. The translation starts by itself when it is here.")
                        .scaledFont(13, weight: .medium).foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let failure {
                Text(failure).scaledFont(13, weight: .medium).foregroundStyle(Theme.danger)
            }
            HStack(spacing: 10) {
                Button("Cancel") { dismiss() }.buttonStyle(SecondaryButtonStyle())
                Button(action: start) {
                    if phase == .translating { Spinner() } else { Text("Translate") }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(target == nil || phase != .choosing)
            }
        }
        .padding(.horizontal, 18).padding(.top, 24).padding(.bottom, 12)
        .frame(minHeight: 420)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .tint(Theme.accent)
        .task { languages = await Self.languages(from: source) }
        // The session stays where the system hands it over; only text crosses to and from this screen.
        .translationTask(configuration) { @Sendable [texts = model.transcript?.segments.map(\.text) ?? []] session in
            guard let pair = await pair else { return }
            do {
                if await !Self.isHere(pair) {
                    // Apple's window, which offers the download. Closing it ends this wait with an error while the
                    // download goes on, and a session asked again then never answers: `fetch` watches for the
                    // language itself, and starts a new session when it is here.
                    await fetch()
                    try await session.prepareTranslation()
                    guard await Self.isHere(pair) else { return }
                }
                await translating()
                await finish(.success(try await Self.translate(texts, with: session)))
            } catch {
                // This session was replaced, or its screen closed: not this one's to report.
                guard !Task.isCancelled else { return }
                guard await phase == .translating else {
                    Diagnostics.log("translation: Apple's window closed: \(error.localizedDescription)")
                    return
                }
                await finish(.failure(error))
            }
        }
        // Until the language is here, whatever became of Apple's window.
        .task(id: phase == .fetching) {
            guard phase == .fetching, let pair else { return }
            let began = Date()
            Diagnostics.log("translation: waiting for \(pair.target.minimalIdentifier)")
            while !Task.isCancelled, phase == .fetching {
                if await Self.isHere(pair) {
                    Diagnostics.log("translation: \(pair.target.minimalIdentifier) here after \(Int(Date().timeIntervalSince(began))) s")
                    // Apple's window, if it is still open, hands over by itself.
                    try? await Task.sleep(for: .seconds(1.5))
                    if !Task.isCancelled, phase == .fetching { configuration?.invalidate() }
                    return
                }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func row(_ choice: Choice) -> some View {
        Button { choose(choice.id) } label: {
            HStack {
                Text(choice.label).scaledFont(16, weight: .semibold)
                Spacer()
                if target == choice.id { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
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

    /// Another language ends the wait for the one before (Apple may still finish its download).
    private func choose(_ id: String) {
        guard id != target else { return }
        target = id
        failure = nil
        phase = .choosing
        configuration = nil
    }

    private func start() {
        guard let pair else { return }
        failure = nil
        configuration = .init(source: pair.source, target: pair.target)
    }

    private func fetch() { phase = .fetching }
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
        defer {
            configuration = nil
            phase = .choosing
        }
        guard let target else { return }
        do {
            let project = try await model.translated(answer.get(), to: target, name: Self.name(of: target))
            dismiss()
            open(project)
        } catch is CancellationError {
            // Closed, or the download was refused: nothing was made, and nothing needs saying.
        } catch {
            Diagnostics.log("translation to \(target) failed: \(error)")
            failure = error.localizedDescription
        }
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
            choices.append(Choice(id: shown, label: name(of: shown).capitalizedAtStart))
        }
        return choices.sorted { $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending }
    }
}

private extension String {
    /// A name at the start of a line: "Chinois simplifié", where the system writes "chinois simplifié".
    var capitalizedAtStart: String { prefix(1).localizedUppercase + dropFirst() }
}
