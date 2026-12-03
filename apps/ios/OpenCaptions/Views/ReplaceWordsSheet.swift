import OpenCaptionsKit
import SwiftUI

/// Replace words: a word (or a run of them) the transcription got wrong everywhere, put right in one go,
/// or a filler word removed everywhere. The engine finds and replaces, whatever the punctuation around the
/// words and, unless it must match, their case, each replacement keeping the timing of the word it stands
/// for. One undo step.
struct ReplaceWordsSheet: View {
    let model: EditorModel
    @Environment(\.dismiss) private var dismiss
    @State private var find = ""
    @State private var replacement = ""
    /// Where the words are (each place's first word, among all the words), worked out as they are typed.
    @State private var places: [Int] = []
    private var found: Int { places.count }
    @State private var replaced: Int?
    @State private var matchCase = false
    @FocusState private var findFocused: Bool

    private var finding: Bool { !find.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Replace words").scaledFont(22, weight: .heavy)
            Text("Every place the words are said, whatever the punctuation around them. Each new word keeps the timing of the one it replaces.")
                .scaledFont(13, weight: .medium).foregroundStyle(Theme.textSecondary)
            field("Find", text: $find).focused($findFocused)
            field("Replace with", text: $replacement)
            Toggle("Match case", isOn: $matchCase).scaledFont(15, weight: .semibold)
            Text(status).scaledFont(13, weight: .medium).foregroundStyle(Theme.textSecondary)
                .frame(minHeight: 18, alignment: .topLeading)
                .accessibilityAddTraits(.updatesFrequently)
            // The first few places, with the words around each, so what will change is seen before it does.
            if finding && found > 0 {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(places.prefix(3), id: \.self) { at in
                        context(at).scaledFont(13).foregroundStyle(Theme.textSecondary).lineLimit(1)
                    }
                    if found > 3 {
                        Text("And \(found - 3) more").scaledFont(13).foregroundStyle(Theme.textSecondary)
                    }
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                Button("Done") { dismiss() }.buttonStyle(SecondaryButtonStyle())
                Button("Replace all", action: apply).buttonStyle(PrimaryButtonStyle())
                    .disabled(found == 0).opacity(found == 0 ? 0.4 : 1)
            }
        }
        .padding(.horizontal, 18).padding(.top, 24).padding(.bottom, 12)
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .tint(Theme.accent)
        .onAppear { findFocused = true }
        .task(id: "\(find)\u{0}\(replacement)\u{0}\(matchCase)") {
            places = await model.replacements(of: find, with: replacement, matchCase: matchCase)
        }
    }

    private var status: LocalizedStringKey {
        if let replaced, !finding { return "Replaced: \(replaced). Undo puts them back." }
        guard finding else { return "" }
        if found == 0 { return "Not in the captions." }
        return replacement.trimmingCharacters(in: .whitespaces).isEmpty
            ? "Found: \(found). Replaced with nothing, they are removed."
            : "Found: \(found)"
    }

    /// The words around the place starting at word `at`, the found ones marked.
    private func context(_ at: Int) -> Text {
        let words = model.transcript?.segments.flatMap { $0.words.map(\.text) } ?? []
        let size = find.split(whereSeparator: \.isWhitespace).count
        let found = words[min(at, words.count)..<min(at + size, words.count)].joined(separator: " ")
        let before = words[max(0, at - 3)..<min(at, words.count)].joined(separator: " ")
        let after = words[min(at + size, words.count)..<min(at + size + 3, words.count)].joined(separator: " ")
        var line = AttributedString("\(at > 3 ? "… " : "")\(before) ")
        var marked = AttributedString(found)
        marked.foregroundColor = Theme.textPrimary
        marked.inlinePresentationIntent = .stronglyEmphasized
        line.append(marked)
        line.append(AttributedString(" \(after)\(at + size + 3 < words.count ? " …" : "")"))
        return Text(line)
    }

    private func field(_ title: LocalizedStringKey, text: Binding<String>) -> some View {
        TextField(title, text: text)
            .submitLabel(.done)
            .onSubmit(apply)
            .noAutocapitalization().autocorrectionDisabled()
            .scaledFont(17, weight: .semibold)
            .padding(.horizontal, 14).padding(.vertical, 12)
            .background(Theme.raised, in: .rect(cornerRadius: 12))
            // Typing again puts away what the last replacement said (clearing the fields after it does not).
            .onChange(of: text.wrappedValue) { _, typed in if !typed.isEmpty { replaced = nil } }
    }

    private func apply() {
        guard found > 0 else { return }
        model.replaceWords(find, with: replacement, matchCase: matchCase)
        replaced = found
        find = ""
        replacement = ""
    }
}
