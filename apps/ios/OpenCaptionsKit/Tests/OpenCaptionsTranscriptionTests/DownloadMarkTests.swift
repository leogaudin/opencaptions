import Foundation
import OpenCaptionsKit
import Testing
@testable import OpenCaptionsTranscription

struct DownloadMarkTests {
    private struct Lost: Error {}

    private func folder() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root.appendingPathComponent("model")
    }

    @Test func aDownloadThatStopsIsNotAModelUntilOneFinishes() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }
        #expect(!DownloadMark.isUnfinished(folder), "a model from before the mark is whole")
        await #expect(throws: Lost.self) {
            try await DownloadMark.during(folder) {
                #expect(DownloadMark.isUnfinished(folder))
                throw Lost()
            }
        }
        #expect(DownloadMark.isUnfinished(folder))
        try await DownloadMark.during(folder) {}
        #expect(!DownloadMark.isUnfinished(folder))
    }

    @Test func aWhisperFolderWithOnlySomeFilesIsNotDownloaded() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root.deletingLastPathComponent()) }
        let whisper = WhisperKitTranscriber(modelsDirectory: root)
        let variant = try #require(SpeechModels.model("large-v3-turbo")).variant
        let model = root.appendingPathComponent("models/argmaxinc/whisperkit-coreml/\(variant)")
        func add(_ part: String) throws {
            let weights = model.appendingPathComponent("\(part).mlmodelc/weights")
            try FileManager.default.createDirectory(at: weights, withIntermediateDirectories: true)
            try Data([1]).write(to: weights.appendingPathComponent("weight.bin"))
        }
        // What a download cut off at its start had left on a phone.
        try FileManager.default.createDirectory(
            at: model.appendingPathComponent("TextDecoder.mlmodelc/analytics"), withIntermediateDirectories: true)
        #expect(!whisper.isDownloaded("large-v3-turbo"))
        try add("TextDecoder")
        #expect(!whisper.isDownloaded("large-v3-turbo"))
        try add("AudioEncoder")
        #expect(whisper.isDownloaded("large-v3-turbo"))
    }

    @Test func everyModelIsListedOnceHoweverOftenItIsAsked() async {
        async let first = TranscriptionLanguages.choices()
        async let second = TranscriptionLanguages.choices()
        for choices in await [first, second] {
            #expect(choices.map(\.id) == SpeechModels.all.map(\.id))
        }
    }
}
