import FluidAudio
import Testing
@testable import OpenCaptionsKit
@testable import OpenCaptionsTranscription

struct CohereTranscriberTests {
    @Test func theModelListNamesTheLanguagesFluidAudioTakes() {
        #expect(SpeechModels.cohereLanguages == Set(CohereAsrConfig.Language.allCases.map(\.rawValue)))
    }

    @Test func itsWordTimesBecomeWordsAsParakeetsPiecesDo() async throws {
        let result = CoherePipeline.TranscriptionResult(
            text: "Hello world.", tokenIds: [], encoderSeconds: 0, decoderSeconds: 0, totalSeconds: 0, cappedWindows: 0,
            tokenTimings: [
                TokenTiming(token: "▁Hello", tokenId: -1, startTime: 0.5, endTime: 0.9, confidence: 0.9),
                TokenTiming(token: "▁world.", tokenId: -1, startTime: 1.2, endTime: 1.6, confidence: 0.8),
            ])
        let transcript = try await TokenMapping.transcript(
            from: CohereTranscriber.tokens(of: result, duration: 2), duration: 2, requestedLanguage: "en",
            languages: SpeechModels.cohereLanguages)
        #expect(transcript.words.map(\.text) == ["Hello", "world."])
        #expect(transcript.words.map(\.start) == [0.5, 1.2])
    }

    func piece(_ text: String, _ start: Double) -> SpeechToken {
        SpeechToken(text: "▁" + text, start: start, end: start + 0.2)
    }

    @Test func charactersAndPunctuationItDidNotTimeAreKeptWithTheirNeighbours() {
        // FluidAudio's text has 钙 and 银, its timings not (its timing head has no label for them), nor the punctuation.
        let timed = ["甲", "等", "金", "属", "和", "金"].enumerated().map { piece($1, Double($0)) }
        let tokens = CohereTranscriber.withUntimedText(timed, text: "钙甲等金属,银和金。")
        #expect(tokens.map(\.text) == ["▁钙甲", "▁等", "▁金", "▁属,", "▁银和", "▁金。"])
        #expect(tokens.map(\.start) == [0, 1, 2, 3, 4, 5], "each keeps its own time")
    }

    @Test func anUntimedWordBetweenSpacesTakesTheTimeBetweenItsNeighbours() {
        let tokens = CohereTranscriber.withUntimedText(
            [piece("Hello", 0), piece("world.", 2)], text: "Hello — world.")
        #expect(tokens.map(\.text) == ["▁Hello", " —", "▁world."])
        #expect(tokens[1].start == 0.2 && tokens[1].end == 2)
    }

    @Test func textThatMatchesIsLeftAsItIs() {
        let timed = [piece("Hello", 0), piece("world.", 1)]
        #expect(CohereTranscriber.withUntimedText(timed, text: "Hello world.") == timed)
    }

    @Test func withoutWordTimesItsTextIsSpreadOverTheAudio() {
        let result = CoherePipeline.TranscriptionResult(
            text: "one two", tokenIds: [], encoderSeconds: 0, decoderSeconds: 0, totalSeconds: 0, cappedWindows: 0)
        let tokens = CohereTranscriber.tokens(of: result, duration: 4)
        #expect(tokens.map(\.start) == [0, 2])
    }
}
