import Foundation
import Testing
@testable import OpenCaptionsKit
@testable import OpenCaptionsTranscription

@Suite struct ModelStorageTests {
    /// A downloaded model as WhisperKit leaves it: a folder with compiled Core ML parts in it.
    func fakeModel(_ id: String, in root: URL, bytes: Int) throws -> WhisperKitTranscriber {
        let transcriber = WhisperKitTranscriber(modelsDirectory: root)
        let variant = try #require(SpeechModels.model(id)).variant
        for (part, size) in [("AudioEncoder", bytes - 45), ("TextDecoder", 45)] {
            let weights = root.appendingPathComponent(
                "models/argmaxinc/whisperkit-coreml/\(variant)/\(part).mlmodelc/weights", isDirectory: true)
            try FileManager.default.createDirectory(at: weights, withIntermediateDirectories: true)
            try Data(repeating: 1, count: size).write(to: weights.appendingPathComponent("weight.bin"))
        }
        return transcriber
    }

    @Test func aModelIsDownloadedMeasuredAndDeleted() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("oc-models-\(UUID())")
        let transcriber = try fakeModel("small", in: root, bytes: 12_345)
        #expect(transcriber.isDownloaded("small"))
        #expect(!transcriber.isDownloaded("large-v3-turbo"))
        #expect(transcriber.sizeOnDisk("small") == 12_345)
        #expect(transcriber.sizeOnDisk("large-v3-turbo") == 0)
        try transcriber.delete("small")
        #expect(!transcriber.isDownloaded("small"))
        #expect(transcriber.sizeOnDisk("small") == 0)
        try transcriber.delete("small")  // nothing to delete is not an error
    }
}
