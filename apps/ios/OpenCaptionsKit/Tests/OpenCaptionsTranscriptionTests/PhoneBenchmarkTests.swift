import Foundation
import Testing
@testable import OpenCaptionsKit
@testable import OpenCaptionsTranscription

/// The clips of `scripts/asr-bench/phone.py export` through the app's own transcription, for `phone.py score`:
/// `OC_BENCH_DIR=DIR OC_BENCH_MODEL=<model id> swift test --filter PhoneBenchmark`. Writes
/// `DIR/results-<model id>.json`: per clip, the words with their start times, and the seconds it took.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["OC_BENCH_DIR"] != nil))
struct PhoneBenchmarkTests {
    struct Clip: Decodable {
        let name: String
        let lang: String
    }

    struct Word: Encodable {
        let text: String
        let start: Double
    }

    struct Result: Encodable {
        let words: [Word]
        let seconds: Double
    }

    @Test func transcribeTheExportedClips() async throws {
        let environment = ProcessInfo.processInfo.environment
        let folder = URL(fileURLWithPath: try #require(environment["OC_BENCH_DIR"]))
        let model = try #require(environment["OC_BENCH_MODEL"])
        let clips = try JSONDecoder().decode([Clip].self, from: Data(contentsOf: folder.appendingPathComponent("manifest.json")))
        let transcriber = LocalTranscriber(
            modelsDirectory: FileManager.default.temporaryDirectory.appendingPathComponent("oc-models"))
        try await transcriber.download(model)
        let covered = try #require(SpeechModels.model(model))
        var results: [String: Result] = [:]
        for clip in clips where covered.covers(clip.lang) {
            let began = Date()
            let source = folder.appendingPathComponent("clips/\(clip.name).wav")
            var transcript: Transcript?
            do {
                transcript = try await transcriber.transcribe(
                    source: source, language: clip.lang, model: model, progress: { _, _ in })
            } catch {
                // Scored as a clip with no words, which a failure must not pass for.
                print("\(clip.name) failed: \(error)")
            }
            results[clip.name] = Result(
                words: (transcript?.words ?? []).map { Word(text: $0.text, start: $0.start) },
                seconds: Date().timeIntervalSince(began))
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(results).write(to: folder.appendingPathComponent("results-\(model).json"))
    }
}
