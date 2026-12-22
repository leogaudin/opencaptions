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
    @State private var failure: String?

    private struct Choice: Identifiable {
        let id: String
        let label: String
    }

    private var working: Bool { configuration != nil }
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
            .disabled(working)
            if let failure {
                Text(failure).scaledFont(13, weight: .medium).foregroundStyle(Theme.danger)
            }
            HStack(spacing: 10) {
                Button("Cancel") { dismiss() }.buttonStyle(SecondaryButtonStyle())
                Button(action: start) {
                    if working { Spinner() } else { Text("Translate") }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(target == nil || working).opacity(target == nil ? 0.4 : 1)
            }
        }
        .padding(.horizontal, 18).padding(.top, 24).padding(.bottom, 12)
        .frame(minHeight: 420)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(working)
        .tint(Theme.accent)
        .task { languages = await Self.languages(from: source) }
        // The session stays where the system hands it over; only text crosses to and from this screen.
        .translationTask(configuration) { @Sendable [texts = model.transcript?.segments.map(\.text) ?? []] session in
            do {
                await finish(.success(try await Self.translate(texts, with: session)))
            } catch {
                await finish(.failure(error))
            }
        }
    }

    private func row(_ choice: Choice) -> some View {
        Button { target = choice.id } label: {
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

    private func start() {
        guard let target else { return }
        failure = nil
        configuration = .init(source: source, target: Locale.Language(identifier: target))
    }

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
        defer { configuration = nil }
        guard let target else { return }
        do {
            let project = try await model.translated(answer.get(), to: target, name: Self.name(of: target))
            dismiss()
            open(project)
        } catch is CancellationError {
            // Closed, or the download was refused: nothing was made, and nothing needs saying.
        } catch {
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
