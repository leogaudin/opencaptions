import Foundation
import OpenCaptionsKit
import Testing

@testable import OpenCaptionsTranscription

/// iOS closes an app that runs out of memory while a model loads, and nothing reports it: the model that
/// was at work is written down, and the next launch knows it.
struct StoppedModelTests {
    private func fresh() -> (String, URL) {
        let suite = "stopped-\(UUID().uuidString)"
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(suite, isDirectory: true)
        return (suite, root)
    }

    @Test func theModelAtWorkWhenTheAppStoppedIsKnownAtTheNextLaunchOnce() throws {
        let (suite, root) = fresh()
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(SpeechModels.parakeetUltraID, forKey: "transcriberWorking")
        #expect(LocalTranscriber(modelsDirectory: root, defaultsSuite: suite).stoppedLastTime == SpeechModels.parakeetUltraID)
        #expect(LocalTranscriber(modelsDirectory: root, defaultsSuite: suite).stoppedLastTime == nil)
    }

    @Test func aTranscriptionThatEndsLeavesNothingWrittenDown() async throws {
        let (suite, root) = fresh()
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let transcriber = LocalTranscriber(modelsDirectory: root, defaultsSuite: suite)
        // Not downloaded, so it fails at once; failing is ending too.
        await #expect(throws: (any Error).self) {
            _ = try await transcriber.transcribe(
                source: root.appendingPathComponent("none.mov"), language: "en", model: "small", progress: { _, _ in })
        }
        #expect(defaults.string(forKey: "transcriberWorking") == nil)
        #expect(LocalTranscriber(modelsDirectory: root, defaultsSuite: suite).stoppedLastTime == nil)
    }
}
