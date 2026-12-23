import AVFoundation
import CoreML
import FluidAudio
import Foundation
import OpenCaptionsKit
#if canImport(UIKit)
    import UIKit
#endif

/// On-device transcription with Cohere Transcribe 2 Nano through FluidAudio (Core ML, the Neural Engine): its INT8
/// encoder, its decoder, and the two small heads that time each word. The model is fetched on demand into
/// FluidAudio's cache, next to Parakeet's (excluded from backup), and never bundled. FluidAudio cuts long audio
/// into 35 s windows itself (at pauses for Japanese and Chinese).
public final class CohereTranscriber: Transcriber {
    private static let repo = Repo.cohereTranscribe2NanoCoreml

    /// The folder holding the model's files: FluidAudio's models folder, under the repository's own name.
    private static var folder: URL {
        AsrModels.defaultCacheDirectory(for: .ultra).deletingLastPathComponent()
            .appendingPathComponent(repo.folderName, isDirectory: true)
    }

    private let cache = PipelineCache()

    public init() {
        #if canImport(UIKit)
            // A loaded model is a few hundred MB: it is let go when memory is wanted, and when the app
            // leaves the screen, as the other engines' are.
            for name in [UIApplication.didReceiveMemoryWarningNotification, UIApplication.didEnterBackgroundNotification] {
                NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [cache] _ in
                    Task { await cache.release() }
                }
            }
        #endif
    }

    public func isDownloaded(_ id: String) -> Bool {
        let files = FileManager.default
        return !DownloadMark.isUnfinished(Self.folder) && ModelNames.CohereTranscribe.requiredModelsWithWordTimestamps.allSatisfy {
            files.fileExists(atPath: Self.folder.appendingPathComponent($0).path)
        }
    }

    /// What the model takes on disk, in bytes (0 if it is not downloaded).
    public func sizeOnDisk(_ id: String) -> Int64 {
        isDownloaded(id) ? DiskUsage.bytes(in: Self.folder) : 0
    }

    /// Removes the model. It downloads again the next time it is chosen.
    public func delete(_ id: String) throws {
        guard FileManager.default.fileExists(atPath: Self.folder.path) else { return }
        try FileManager.default.removeItem(at: Self.folder)
    }

    /// Lets go of the model in memory, and returns once it is gone.
    public func releaseModels() async {
        await cache.release()
    }

    /// Loads the downloaded model into memory, and returns once it is loaded (or failed to).
    public func load(_ id: String) async {
        guard isDownloaded(id) else { return }
        _ = try? await cache.models(from: Self.folder)
    }

    /// Downloads the model, reporting the fraction done against its known size (megabytes), as bytes
    /// arrive on disk. Does nothing if it is there.
    public func download(_ id: String, megabytes: Int, progress: @escaping @Sendable (Double) -> Void) async throws {
        guard !isDownloaded(id) else { return }
        let expected = Double(megabytes) * 1_000_000
        let folder = Self.folder
        let watcher = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(300))
                progress(min(0.99, Double(DiskUsage.bytes(in: folder)) / expected))
            }
        }
        defer { watcher.cancel() }
        // The encoder, the decoder and the word timing heads: the default set of the repository.
        try await DownloadMark.during(folder) {
            try await ModelHub.download(
                Self.repo, to: AsrModels.defaultCacheDirectory(for: .ultra).deletingLastPathComponent())
        }
        watcher.cancel()
        _ = await watcher.result
        progress(1)
        var excluded = folder
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? excluded.setResourceValues(values)
    }

    public func transcribe(
        source: URL, language: String?, model: String,
        progress: @escaping @Sendable (Double, String) -> Void
    ) async throws -> Transcript {
        guard isDownloaded(model) else { throw TranscriptionError.modelNotDownloaded(model) }
        let requested = language.flatMap { $0 == "auto" ? nil : $0 }
        // Without a language, the model detects it.
        var named: CohereAsrConfig.Language?
        if let requested {
            guard let known = CohereAsrConfig.Language(rawValue: requested),
                SpeechModels.cohereLanguages.contains(requested)
            else { throw TranscriptionError.unsupportedLanguage(requested) }
            named = known
        }

        // The model loads while the audio is read (and may already be loaded, or loading, from `preload`).
        let loading = Task { try await cache.models(from: Self.folder) }
        progress(0, KitStrings.localized("Reading the audio…"))
        let samples: [Float]
        let duration: Double
        do {
            samples = try await AudioExtractor.samples(from: source)
            duration = try await AVURLAsset(url: source).load(.duration).seconds
        } catch {
            loading.cancel()
            throw error
        }

        // The first load on a device is Core ML preparing the Neural Engine plan, which can take a while.
        progress(0, KitStrings.localized("Optimizing for this device… A few minutes, once. Later transcriptions are much faster."))
        let models = try await loading.value
        progress(0, KitStrings.localized("Transcribing…"))
        // Verbatim, as captions show what is said; windows with nothing audible are not decoded.
        let result = try await CoherePipeline().transcribeLong(
            audio: samples, models: models, language: named, transcriptMode: .verbatim, skipSilentWindows: true)
        try Task.checkCancellation()

        let seconds = duration.isFinite ? duration : Double(samples.count) / AudioExtractor.sampleRate
        let transcript = try await TokenMapping.transcript(
            from: Self.tokens(of: result, duration: seconds), duration: seconds, requestedLanguage: requested,
            languages: SpeechModels.cohereLanguages)
        progress(1, KitStrings.localized("Done"))
        // Replacing someone's captions with nothing is never what they asked for.
        guard !transcript.segments.isEmpty else { throw TranscriptionError.noSpeech }
        return transcript
    }

    /// The model's word times, as Parakeet's pieces (a word with a leading ▁; for Japanese and Chinese, each
    /// decoder piece), with the text they leave out put back (`withUntimedText`); if it gave none, its text spread
    /// evenly over the audio, which reads far better than dropping recognised speech.
    static func tokens(of result: CoherePipeline.TranscriptionResult, duration: Double) -> [SpeechToken] {
        if let timings = result.tokenTimings, !timings.isEmpty {
            let timed = timings.map {
                SpeechToken(text: $0.token, start: $0.startTime, end: $0.endTime, confidence: Double($0.confidence))
            }
            return withUntimedText(timed, text: result.text)
        }
        let words = result.text.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return [] }
        let step = duration / Double(words.count)
        return words.enumerated().map { index, word in
            SpeechToken(text: " " + word, start: step * Double(index), end: step * Double(index + 1))
        }
    }

    /// The timed pieces with the rest of the transcript put back. The model times only what its timing head has
    /// labels for: punctuation and, in Japanese and Chinese, its rarer characters (钙, 桥, 敵) are in `text`
    /// but untimed, and captions would lose them. Untimed text joined to the piece before it (a full stop, a
    /// comma) goes with that piece; joined to the piece after it (a rare character before a timed one), with
    /// that one; a whole untimed word between two spaces takes the time between its neighbours.
    static func withUntimedText(_ timed: [SpeechToken], text: String) -> [SpeechToken] {
        var tokens: [SpeechToken] = []
        var cursor = text.startIndex
        var previousEnd = 0.0
        for var piece in timed {
            let word = piece.text.replacingOccurrences(of: "▁", with: "")
            guard !word.isEmpty, let found = text.range(of: word, range: cursor..<text.endIndex) else {
                tokens.append(piece)
                continue
            }
            let gap = text[cursor..<found.lowerBound]
            cursor = found.upperBound
            let (before, between, after) = split(gap)
            if !before.isEmpty {
                if tokens.isEmpty { piece.text = before + piece.text } else { tokens[tokens.count - 1].text += before }
            }
            for untimed in between {
                tokens.append(SpeechToken(text: " " + untimed, start: previousEnd, end: max(previousEnd, piece.start)))
            }
            if !after.isEmpty { piece.text = piece.text.hasPrefix("▁") ? "▁" + after + word : after + piece.text }
            tokens.append(piece)
            previousEnd = piece.end
        }
        let rest = text[cursor...].trimmingCharacters(in: .whitespaces)
        if !rest.isEmpty, !tokens.isEmpty { tokens[tokens.count - 1].text += rest }
        return tokens
    }

    /// Untimed text between two timed pieces: what is joined to the piece before (up to the first space, or its
    /// leading punctuation when there is no space), whole words between spaces, and what is joined to the piece
    /// after.
    private static func split(_ gap: Substring) -> (before: String, between: [String], after: String) {
        let parts = gap.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        if parts.count == 1 {
            let punctuation = gap.prefix { $0.isPunctuation || $0.isSymbol }
            return (String(punctuation), [], String(gap.dropFirst(punctuation.count)))
        }
        let middle = parts.dropFirst().dropLast().filter { !$0.isEmpty }
        return (parts[0], Array(middle), parts[parts.count - 1])
    }
}

/// The one loaded model, shared by whoever asks for it while it loads and afterwards, so that it is loaded once.
private actor PipelineCache {
    private var current: Task<CoherePipeline.LoadedModels, Error>?

    func models(from folder: URL) async throws -> CoherePipeline.LoadedModels {
        let task =
            current
            ?? Task {
                try await CoherePipeline.loadModels(
                    encoderDir: folder, decoderDir: folder, vocabDir: folder, model: .transcribe2Nano)
            }
        current = task
        do {
            return try await task.value
        } catch {
            // A failed load is not kept: the next one tries again.
            current = nil
            throw error
        }
    }

    func release() async {
        guard let task = current else { return }
        current = nil
        task.cancel()
        _ = try? await task.value
    }
}
