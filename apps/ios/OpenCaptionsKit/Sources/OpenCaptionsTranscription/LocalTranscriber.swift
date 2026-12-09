import Foundation
import OpenCaptionsKit

/// The phone's own transcription: the model that was chosen, run by the engine that goes with it
/// (`SpeechModel.engine`). The app talks to this and never to an engine, so a model is added by listing
/// it in `SpeechModels` and, if it needs one, an engine here.
public final class LocalTranscriber: Transcriber {
    private let whisper: WhisperKitTranscriber
    private let parakeet = ParakeetTranscriber()
    private let cohere = CohereTranscriber()

    /// The model that was loading or transcribing when the app last stopped without finishing: on a phone
    /// short of memory, iOS closes the app, which no error reports. Read once, at launch.
    public let stoppedLastTime: String?
    /// Where that is written down: the app's defaults, or a suite of their own for a test.
    private let suite: String?
    private var defaults: UserDefaults { suite.flatMap(UserDefaults.init(suiteName:)) ?? .standard }
    private static let workingKey = "transcriberWorking"

    public init(modelsDirectory: URL, defaultsSuite: String? = nil) {
        whisper = WhisperKitTranscriber(modelsDirectory: modelsDirectory)
        suite = defaultsSuite
        let defaults = defaultsSuite.flatMap(UserDefaults.init(suiteName:)) ?? .standard
        stoppedLastTime = defaults.string(forKey: Self.workingKey)
        defaults.removeObject(forKey: Self.workingKey)
    }

    /// Runs `work` with `id` written down as the model at work, so that if the app is closed meanwhile the
    /// next launch knows which (`stoppedLastTime`). Only this engine's model is held: a model is hundreds of
    /// MB, and a phone with 3 or 4 GB is stopped by two at once.
    private func working<T>(_ id: String, _ work: () async throws -> T) async rethrows -> T {
        let keeping = engine(id)
        if keeping != .whisperKit { await whisper.releaseModels() }
        if keeping != .parakeet { await parakeet.releaseModels() }
        if keeping != .cohere { await cohere.releaseModels() }
        defaults.set(id, forKey: Self.workingKey)
        defer { defaults.removeObject(forKey: Self.workingKey) }
        return try await work()
    }

    private func engine(_ id: String) -> SpeechEngine {
        SpeechModels.model(id)?.engine ?? .whisperKit
    }

    public func isDownloaded(_ id: String) -> Bool {
        switch engine(id) {
        case .whisperKit: whisper.isDownloaded(id)
        case .parakeet: parakeet.isDownloaded(id)
        case .cohere: cohere.isDownloaded(id)
        case .appleSpeech: true  // iOS holds it, and Apple fetches a language the first time it is used
        }
    }

    /// What a downloaded model takes on disk, in bytes (0 if it is not downloaded, or is built in).
    public func sizeOnDisk(_ id: String) -> Int64 {
        switch engine(id) {
        case .whisperKit: whisper.sizeOnDisk(id)
        case .parakeet: parakeet.sizeOnDisk(id)
        case .cohere: cohere.sizeOnDisk(id)
        case .appleSpeech: 0
        }
    }

    /// Removes a downloaded model. It downloads again the next time it is chosen.
    public func delete(_ id: String) throws {
        switch engine(id) {
        case .whisperKit: try whisper.delete(id)
        case .parakeet: try parakeet.delete(id)
        case .cohere: try cohere.delete(id)
        case .appleSpeech: break
        }
    }

    /// Downloads a model, reporting the fraction done. Does nothing if it is there, or built in.
    public func download(_ id: String, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws {
        guard let model = SpeechModels.model(id) else { throw TranscriptionError.unknownModel(id) }
        switch model.engine {
        case .whisperKit: try await whisper.download(id, progress: progress)
        case .parakeet: try await parakeet.download(id, megabytes: model.megabytes, progress: progress)
        case .cohere: try await cohere.download(id, megabytes: model.megabytes, progress: progress)
        case .appleSpeech: break
        }
        // The default model is the one people use, just downloaded to be used: have it loaded by the time they ask.
        if id == SpeechModels.defaultID { preload(id) }
    }

    /// Starts loading a downloaded model into memory, so that it is ready by the time someone has picked a
    /// language and asked to transcribe.
    /// Not the model that was at work when the app last stopped: it waits until someone asks for it.
    public func preload(_ id: String) {
        guard id != stoppedLastTime, engine(id) != .appleSpeech else { return }
        Task {
            await working(id) {
                switch engine(id) {
                case .whisperKit: await whisper.load(id)
                case .parakeet: await parakeet.load(id)
                case .cohere: await cohere.load(id)
                case .appleSpeech: break
                }
            }
        }
    }

    /// Lets go of the models in memory, for work that needs the memory more (a save, with 4K frames in
    /// flight): the next transcription loads one again. Returns once they are gone, so the work that
    /// wanted the memory starts with it free.
    public func releaseModels() async {
        await whisper.releaseModels()
        await parakeet.releaseModels()
        await cohere.releaseModels()
    }

    public func transcribe(
        source: URL, language: String?, model: String,
        progress: @escaping @Sendable (Double, String) -> Void
    ) async throws -> Transcript {
        let transcript = try await working(model) {
            try await transcribeWithEngine(source: source, language: language, model: model, progress: progress)
        }
        // Whatever the engine invented past the end of the video is not kept; if nothing else is left, there was no speech.
        let bounded = transcript.withinDuration()
        guard !bounded.segments.isEmpty else { throw TranscriptionError.noSpeech }
        return bounded
    }

    private func transcribeWithEngine(
        source: URL, language: String?, model: String,
        progress: @escaping @Sendable (Double, String) -> Void
    ) async throws -> Transcript {
        switch engine(model) {
        case .whisperKit:
            return try await whisper.transcribe(source: source, language: language, model: model, progress: progress)
        case .parakeet:
            return try await parakeet.transcribe(source: source, language: language, model: model, progress: progress)
        case .cohere:
            return try await cohere.transcribe(source: source, language: language, model: model, progress: progress)
        case .appleSpeech:
            #if canImport(Speech) && compiler(>=6.2)
                if #available(iOS 26.0, macOS 26.0, *) {
                    return try await AppleSpeechTranscriber().transcribe(
                        source: source, language: language, model: model, progress: progress)
                }
            #endif
            throw TranscriptionError.unknownModel(model)
        }
    }
}
