import Foundation
import Testing
@testable import OpenCaptionsKit

/// The words and segments are the engine's, held to apps/engine/testdata/token-words.json there; these check
/// the app's side: the pieces reach the engine and the transcript comes back whole, in the right language.
@Suite struct TokenMappingTests {
    private func token(_ text: String, _ start: Double, _ end: Double, _ confidence: Double = 1) -> SpeechToken {
        SpeechToken(text: text, start: start, end: end, confidence: confidence)
    }

    @Test func piecesAreJoinedIntoWordsAtASpaceOrASentencePieceMarker() async throws {
        let words = try await CaptionEngine.shared.words(from: [
            token(" C", 0.16, 0.24, 0.9), token("ute", 0.24, 0.40, 0.7),
            token("▁little", 0.40, 0.72), token(".", 0.72, 0.80),
        ])
        #expect(words.map(\.text) == ["Cute", "little."])
        #expect(abs(words[0].start - 0.16) < 1e-6 && abs(words[0].end - 0.40) < 1e-6)
        #expect(abs(words[0].confidence - (0.9 * 0.7).squareRoot()) < 1e-6, "the pieces' geometric mean")
    }

    @Test func segmentsEndAtSentencesAndTheRestFormsTheLast() async throws {
        let tokens = [
            token(" Hello", 0, 0.4), token(" there.", 0.4, 0.9),
            token(" How", 1.2, 1.4), token(" are", 1.4, 1.6), token(" you?", 1.6, 2.0),
            token(" Fine", 2.4, 2.8),
        ]
        let transcript = try await TokenMapping.transcript(from: tokens, duration: 3, requestedLanguage: nil)
        #expect(transcript.segments.map(\.text) == ["Hello there.", "How are you?", "Fine"])
        #expect(transcript.segments.map(\.id) == ["1", "2", "3"])
        #expect(abs(transcript.segments[1].start - 1.2) < 1e-6 && abs(transcript.segments[1].end - 2.0) < 1e-6)
        #expect(transcript.duration == 3)
    }

    @Test func aRequestedLanguageIsKeptAndMarkedManual() async throws {
        let transcript = try await TokenMapping.transcript(from: [token(" hi", 0, 1)], duration: 1, requestedLanguage: "fr")
        #expect(transcript.language == "fr")
        #expect(transcript.languageDetection == .manual)
    }

    @Test func withNoLanguageTheTextSaysWhichOneAmongTheOnesTheModelCovers() async throws {
        let french = "Bonjour à tous, nous sommes réunis aujourd'hui pour parler de la forêt."
            .split(separator: " ").enumerated().map { token(" " + $1, Double($0), Double($0) + 0.5) }
        let transcript = try await TokenMapping.transcript(
            from: french, duration: 12, requestedLanguage: "auto", languages: SpeechModels.parakeetLanguages)
        #expect(transcript.language == "fr")
        #expect(transcript.languageDetection == .auto)
    }

    @Test func textInALanguageTheModelDoesNotCoverIsNotLabelledWithIt() {
        // Whatever the text is recognised as, the answer is one of the languages offered.
        let language = TokenMapping.language(of: "Bonjour à tous, nous sommes réunis aujourd'hui.", among: ["de"])
        #expect(language == nil || language == "de")
    }
}
