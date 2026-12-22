import Foundation
import NaturalLanguage

/// Captions in another language: each segment (a sentence) translated whole, then cut into words the
/// captions can light up one after the other.
public enum CaptionTranslation {
    /// The languages written without spaces between words, whose words the system finds.
    private static let unspaced: Set<String> = ["zh", "ja", "th", "lo", "my", "km"]

    /// The words of a line, as `language` (a BCP 47 tag) writes them, punctuation kept with the word
    /// it follows (or, for an opening mark, comes before).
    public static func words(of text: String, language: String) -> [String] {
        let spaced = text.split(whereSeparator: \.isWhitespace).map(String.init)
        let code = Locale.Language(identifier: language).languageCode?.identifier ?? language
        guard unspaced.contains(code) else { return spaced }
        return spaced.flatMap { cut($0, code: code) }
    }

    private static func cut(_ run: String, code: String) -> [String] {
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.setLanguage(NLLanguage(rawValue: code == "zh" ? "zh-Hans" : code))
        tokenizer.string = run
        var words: [String] = []
        // What stands before the next word: an opening quote or bracket.
        var opening = ""
        var at = run.startIndex
        func between(_ end: String.Index) {
            for mark in run[at..<end] {
                if words.isEmpty || "「『（《〈【“‘([".contains(mark) || !opening.isEmpty {
                    opening.append(mark)
                } else {
                    words[words.count - 1].append(mark)
                }
            }
        }
        tokenizer.enumerateTokens(in: run.startIndex..<run.endIndex) { range, _ in
            between(range.lowerBound)
            let word = String(run[range])
            // Japanese endings and particles belong to the word before them, not on their own.
            if code == "ja", opening.isEmpty, at == range.lowerBound, let last = words.last,
                word.unicodeScalars.allSatisfy({ (0x3040...0x309F).contains($0.value) }), last.count < 6
            {
                words[words.count - 1] = last + word
            } else {
                words.append(opening + word)
                opening = ""
            }
            at = range.upperBound
            return true
        }
        between(run.endIndex)
        if !opening.isEmpty { words.append(opening) }
        return words
    }
}
