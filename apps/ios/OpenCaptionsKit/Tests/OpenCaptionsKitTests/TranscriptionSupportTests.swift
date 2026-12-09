import AVFoundation
import Foundation
import Testing
@testable import OpenCaptionsKit

@Suite struct TranscriptionSupportTests {
    @Test func theModelTableIsAscendingAndTheDefaultIsInIt() {
        let models = SpeechModels.all.filter { !$0.isBuiltIn }
        #expect(Set(SpeechModels.all.map(\.id)).count == SpeechModels.all.count)
        #expect(models.map(\.megabytes) == models.map(\.megabytes).sorted())
        #expect(SpeechModels.model(SpeechModels.defaultID)?.id == SpeechModels.parakeetUltraID)
        #expect(SpeechModels.model("large-v3") == nil, "the one Large v3 is the 627 MB build")
        #expect(SpeechModels.all.allSatisfy { !$0.englishOnly }, "multilingual models only")
        #expect(SpeechModels.model("nonsense") == nil)
        #expect(models.allSatisfy { $0.megabytes > 0 })
        #expect(models.filter { $0.engine == .whisperKit }.allSatisfy { !$0.variant.isEmpty }, "WhisperKit names a folder")
    }

    /// The phone's models through the engine's choice, as the transcribe sheet asks it.
    @Test func eachLanguageIsOfferedTheModelsThatCoverItOneRecommended() async throws {
        func choice(_ language: String, remembered: [String: String] = [:]) async throws -> TranscriptionChoice {
            try await CaptionEngine.shared.transcriptionChoice(.init(
                models: SpeechModels.all.map(\.choice), languages: ["en", "fr", "ja", "tr", "uk"], language: language,
                preferred: [], remembered: remembered))
        }
        #expect(try await choice("fr").recommended == SpeechModels.parakeetUltraID)
        #expect(try await choice("ja").recommended == SpeechModels.cohereNanoID)
        #expect(try await choice("tr").recommended == "large-v3-turbo")
        let japanese = try await choice("ja")
        #expect(!japanese.models.contains(SpeechModels.parakeetUltraID), "Parakeet has no Japanese")
        #expect(japanese.languages.first { $0.code == "ja" }?.flag == "\u{1F1EF}\u{1F1F5}")
        #expect(try await choice("fr", remembered: ["fr": "small"]).model == "small", "the last one used for it")
    }

    @Test func aModelThatCoversSomeLanguagesIsNeverAskedForAnother() throws {
        for id in [SpeechModels.parakeetUltraID, SpeechModels.parakeetReduxID] {
            let parakeet = try #require(SpeechModels.model(id))
            #expect(parakeet.engine == .parakeet)
            #expect(parakeet.covers("fr") && parakeet.covers("ru"))
            #expect(!parakeet.covers("ja") && !parakeet.covers("tr") && !parakeet.covers("zh"))
            #expect(parakeet.covers(nil) && parakeet.covers("auto"), "detecting is the model's business")
        }
        let whisper = try #require(SpeechModels.model("large-v3-turbo"))
        #expect(whisper.covers("ja") && whisper.covers("tr"))
        let cohere = try #require(SpeechModels.model(SpeechModels.cohereNanoID))
        #expect(cohere.engine == .cohere)
        #expect(cohere.covers("ja") && cohere.covers("ko") && cohere.covers("zh") && cohere.covers("fr"))
        #expect(!cohere.covers("ru") && !cohere.covers("tr") && !cohere.covers("id"), "not among its 14")
    }

    @Test func appleSpeechIsBuiltInAndOnlyWhereIOSHasIt() {
        let apple = SpeechModels.model(SpeechModels.appleSpeechID)
        if #available(iOS 26.0, macOS 26.0, *) {
            #expect(apple?.isBuiltIn == true)
            #expect(apple?.engine == .appleSpeech)
        } else {
            #expect(apple == nil)
        }
    }

    @Test func audioComesOutAs16kHzMono() async throws {
        let samples = try await AudioExtractor.samples(from: try SampleVideo.tone(seconds: 2))
        #expect(abs(samples.count - 32_000) < 400, "two seconds at 16 kHz, got \(samples.count)")
        let rms = (samples.map { $0 * $0 }.reduce(0, +) / Float(samples.count)).squareRoot()
        // The system's mixdown to mono keeps power (channels sum at -3 dB), so a
        // correlated stereo tone comes out ~1.4x louder; what matters is that it is there.
        #expect(rms > 0.3 && rms < 0.8, "the tone survives resampling, got \(rms)")
    }

    @Test func aVideoWithoutAudioIsReportedNotSilentlyEmpty() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).mov")
        try await SampleVideo.write(to: url)
        await #expect(throws: TranscriptionError.noAudio) {
            try await AudioExtractor.samples(from: url)
        }
    }
}
