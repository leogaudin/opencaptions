import Foundation
import NaturalLanguage

/// A piece of text with the time it was spoken, as a transducer model (Parakeet) reports it:
/// SentencePiece pieces, a leading space (or ▁) marking the start of a word.
public struct SpeechToken: Codable, Equatable, Sendable {
    public var text: String
    public var start: Double
    public var end: Double
    public var confidence: Double

    public init(text: String, start: Double, end: Double, confidence: Double = 1) {
        self.text = text
        self.start = start
        self.end = end
        self.confidence = confidence
    }
}

/// A model's tokens in the API's `Transcript` shape, so its transcripts and the server's are
/// interchangeable. The words and the segments are the transcript crate's (`tokens.rs` in
/// apps/engine/transcript, shipped in the engine library, which the server's
/// `sherpa.py` mirrors and the agent runs too); the language, when none was asked for, is told
/// from the text.
public enum TokenMapping {
    public static func transcript(
        from tokens: [SpeechToken], duration: Double, requestedLanguage: String?, languages: Set<String>? = nil,
        engine: CaptionEngine = .shared
    ) async throws -> Transcript {
        let words = try await engine.words(from: tokens)
        let requested = requestedLanguage.flatMap { $0 == "auto" ? nil : $0 }
        let language = requested ?? Self.language(of: words.map(\.text).joined(separator: " "), among: languages) ?? "en"
        return Transcript(
            language: language, languageDetection: requested == nil ? .auto : .manual, duration: duration,
            segments: try await engine.segments(from: words))
    }

    /// The language of some text, among the ones a model covers (any, if it covers any); nil if the
    /// text says nothing.
    public static func language(of text: String, among languages: Set<String>?) -> String? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        let ranked = recognizer.languageHypotheses(withMaximum: 5).sorted { $0.value > $1.value }
        for (language, _) in ranked {
            let code = language.rawValue.split(separator: "-").first.map(String.init) ?? language.rawValue
            if languages?.contains(code) ?? true { return code }
        }
        return nil
    }
}
