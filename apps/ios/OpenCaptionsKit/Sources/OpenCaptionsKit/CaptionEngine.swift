import Foundation
import OpenCaptionsEngine

public struct EngineError: Error, Equatable, Sendable, LocalizedError {
    public let message: String
    public var errorDescription: String? { message }
}

/// A rectangle in frame pixels, the engine's own coordinates.
public struct FrameRect: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public func contains(x px: Double, y py: Double) -> Bool {
        px >= x && px <= x + width && py >= y && py <= y + height
    }
}

/// The caption showing at the last rendered time, for the editor to manipulate.
public struct ActiveCaption: Equatable, Sendable {
    /// The block rectangle, for dragging the whole caption.
    public var bounds: FrameRect
    /// Flat index of the caption's first word: word N here is transcript word `index + N`.
    public var index: Int
    /// Each word's rectangle in line order, for picking the word under a tap.
    public var words: [FrameRect]
}

/// A subtitle file format; the raw value is the engine's.
public enum SubtitleFormat: UInt32, Sendable {
    case srt = 0
    case vtt = 1

    public var fileExtension: String { self == .srt ? "srt" : "vtt" }
}

/// One caption as the viewer sees it: words `from`..<`from + count` in reading order.
public struct CaptionLine: Codable, Equatable, Sendable {
    public var from: Int
    public var count: Int
    public var start: Double
    public var end: Double
    public var text: String
}

/// A caption position along one axis after magnetism toward the frame's centre and margins.
public struct SnappedAxis: Equatable, Sendable {
    public var position: Double
    /// The guide line the block is on, a share of the axis, or nil if it is free.
    public var line: Double?
}

public enum CaptionEdge: Int32, Sendable {
    case start = 0
    case end = 1
}

/// The caption engine: the same Rust library the server and the browser draw with.
///
/// The only code that calls `oc_*`. The engine's fonts are one book for the whole
/// process, and its calls are allowed from any thread if they are serialized, which an
/// actor guarantees: every method here is synchronous inside the actor, so a result
/// or a frame is copied out before the next call can run. Hence one shared instance:
/// two would not give two engines, only two callers of one. A scene is a handle of its
/// own: the one the preview and the export draw (`setScene`) and the short-lived ones
/// of a tile do not disturb each other.
public actor CaptionEngine {
    public static let shared = CaptionEngine()

    private var bundledFamilies: [String]?
    /// The engine's handle for the scene last set (0 for none).
    private var scene: UInt32 = 0
    /// When a font family could not be fetched, so it is not asked for again at every change of
    /// the scene: offline, each would repeat the whole failed round trip before the caption drew.
    private var missingFonts: [String: Date] = [:]
    private static let fontRetryInterval: TimeInterval = 30

    // MARK: Buffers

    /// Copies `bytes` into engine memory. The call it is passed to takes ownership,
    /// so Swift never frees it.
    private func put(_ bytes: [UInt8]) -> (UnsafeMutablePointer<UInt8>, Int) {
        let ptr = oc_alloc(bytes.count)!
        bytes.withUnsafeBufferPointer { src in
            if let base = src.baseAddress { ptr.update(from: base, count: bytes.count) }
        }
        return (ptr, bytes.count)
    }

    private func put(_ string: String) -> (UnsafeMutablePointer<UInt8>, Int) {
        put(Array(string.utf8))
    }

    private func put(_ data: Data) -> (UnsafeMutablePointer<UInt8>, Int) {
        put([UInt8](data))
    }

    private func put<T: Encodable>(json value: T) throws -> (UnsafeMutablePointer<UInt8>, Int) {
        put(try JSONEncoder().encode(value))
    }

    /// The bytes the last call left in the result buffer.
    private func result() -> Data {
        Data(bytes: oc_result_ptr(), count: oc_result_len())
    }

    private func failure() -> EngineError {
        EngineError(message: String(decoding: result(), as: UTF8.self))
    }

    /// The result buffer as little-endian `Float32`s (geometry calls leave quads there).
    private func floats(_ data: Data) -> [Double] {
        data.withUnsafeBytes { raw in
            (0..<raw.count / 4).map { Double(raw.loadUnaligned(fromByteOffset: $0 * 4, as: Float.self)) }
        }
    }

    // MARK: Fonts

    /// Registers every font file in `directory`, in the order the server and the
    /// browser use (file names by byte order), so glyph fallback picks the same face.
    /// Done once; later calls return the families found the first time.
    @discardableResult
    public func registerBundledFonts(in directory: URL) throws -> [String] {
        if let bundledFamilies { return bundledFamilies }
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
            .filter { ["ttf", "otf"].contains(($0 as NSString).pathExtension.lowercased()) }
            .sorted { Array($0.utf8).lexicographicallyPrecedes(Array($1.utf8)) }
        var families: [String] = []
        for name in names {
            let data = try Data(contentsOf: directory.appendingPathComponent(name))
            let (ptr, len) = put(data)
            if oc_add_font(ptr, len) == 1 {
                // A family of several files (an italic beside its upright) is listed once.
                let family = String(decoding: result(), as: UTF8.self)
                if !families.contains(family) { families.append(family) }
            }
        }
        bundledFamilies = families
        return families
    }

    public func hasFont(_ family: String) -> Bool {
        let (ptr, len) = put(family)
        return oc_has_font(ptr, len) == 1
    }

    /// Registers a font a style asked for, under that family name. Returns whether it parsed.
    public func addRequestedFont(family: String, data: Data) -> Bool {
        let (np, nl) = put(family)
        let (dp, dl) = put(data)
        return oc_add_requested_font(np, nl, dp, dl) == 1
    }

    // MARK: Drawing

    private struct SceneInput: Encodable {
        var transcript: Transcript
        var style: StyleConfig
        var width: Int
        var height: Int
        var captionOffsetMs: Int
        var watermark: String?
        var fallbackFonts: [String] = []

        enum CodingKeys: String, CodingKey {
            case transcript, style, width, height, watermark
            case fallbackFonts = "fallback_fonts"
            case captionOffsetMs = "caption_offset_ms"
        }
    }

    /// Lays out the captions for a transcript, style and frame size. A `watermark` is drawn by the
    /// engine in a corner of every frame, so the preview and the export carry the same one.
    public func setScene(
        transcript: Transcript, style: StyleConfig, width: Int, height: Int, captionOffsetMs: Int,
        watermark: String? = nil, fallbackFonts: [String] = []
    ) throws {
        let input = SceneInput(
            transcript: transcript, style: style, width: width, height: height,
            captionOffsetMs: captionOffsetMs, watermark: watermark, fallbackFonts: fallbackFonts
        )
        try apply(input)
    }

    /// Lays the scene out and returns its handle; the caller frees it (`oc_scene_free`) or keeps it.
    private func newScene(_ input: SceneInput) throws -> UInt32 {
        let (ptr, len) = try put(json: input)
        return try newScene(ptr, len)
    }

    private func newScene(_ ptr: UnsafeMutablePointer<UInt8>, _ len: Int) throws -> UInt32 {
        let handle = oc_scene_new(ptr, len)
        guard handle != 0 else { throw failure() }
        return handle
    }

    private func apply(_ input: SceneInput) throws {
        use(try newScene(input))
    }

    private func use(_ next: UInt32) {
        if scene != 0 { oc_scene_free(scene) }
        scene = next
    }

    /// A scene as the JSON the engine takes: how a test gives this build what it gives the others.
    func setScene(json: Data) throws {
        let (ptr, len) = put(json)
        use(try newScene(ptr, len))
    }

    /// A tile per style: a sample caption in it, as the engine draws the web's too, and a look that
    /// blends laid over the card and its light half (`tile::tile`). The same drawing as the preview and the
    /// export, so a tile cannot disagree with the result, and no scene of the editor's is touched. Fonts must
    /// have been made available (`ensureFont`) already.
    /// `sample` draws the letters in the sample colours, which every blend shows something of.
    public func tiles(of styles: [StyleConfig], sample: Bool = false) -> [CaptionFrame?] {
        struct Input: Encodable {
            let style: StyleConfig
            let sample: Bool
        }
        return styles.map { style in
            guard let (ptr, len) = try? put(json: Input(style: style, sample: sample)) else { return nil }
            let width = Int(oc_tile(ptr, len))
            guard width > 0 else { return nil }
            let rgba = result()
            return CaptionFrame(width: width, height: rgba.count / 4 / width, rgba: rgba)
        }
    }

    /// The overlay at `t` seconds, or nil when it is unchanged since the last call.
    public func render(at t: Double) -> CaptionFrame? { frame(of: scene, at: t) }

    private func frame(of scene: UInt32, at t: Double) -> CaptionFrame? {
        guard oc_render(scene, Float(t)) == 1, let pixels = oc_frame_ptr(scene) else { return nil }
        let (w, h) = (Int(oc_frame_width(scene)), Int(oc_frame_height(scene)))
        return CaptionFrame(width: w, height: h, rgba: Data(bytes: pixels, count: w * h * 4))
    }

    /// The caption showing at the last rendered time, or nil when none shows.
    public func activeCaption() -> ActiveCaption? {
        let index = oc_active_index(scene)
        guard index >= 0, oc_active_bounds(scene) == 1 else { return nil }
        let box = floats(result())
        _ = oc_active_word_rects(scene)
        let flat = floats(result())
        guard box.count == 4 else { return nil }
        let words = stride(from: 0, to: flat.count - 3, by: 4).map {
            FrameRect(x: flat[$0], y: flat[$0 + 1], width: flat[$0 + 2], height: flat[$0 + 3])
        }
        return ActiveCaption(
            bounds: FrameRect(x: box[0], y: box[1], width: box[2], height: box[3]),
            index: Int(index), words: words
        )
    }

    /// Where the watermark sits in the frame, or nil without one.
    public func watermarkRect() -> FrameRect? {
        guard oc_watermark_rect(scene) == 1 else { return nil }
        let f = floats(result())
        return f.count == 4 ? FrameRect(x: f[0], y: f[1], width: f[2], height: f[3]) : nil
    }

    /// Magnetism for dragging the caption along one axis (`oc_snap_axis`): the block's start, middle and
    /// end are pulled to the frame's near margin, centre and far margin. `position` is where the block is held
    /// (a share of the axis) and `anchor` which part of it that is; `extent` its length and `margin` the
    /// margins, shares of the axis; `size` the axis as shown and `threshold` the pull, both in points.
    public nonisolated static func snappedAxis(
        position: Double, extent: Double, anchor: BlockAnchor, size: Double, threshold: Double, margin: Double
    ) -> SnappedAxis {
        var v = [Float](repeating: 0, count: 2)
        oc_snap_axis(
            Float(position), Float(extent), Float(anchor.fraction), Float(size), Float(threshold), Float(margin), &v)
        return SnappedAxis(position: Double(v[0]), line: v[1] < 0 ? nil : Double(v[1]))
    }

    // MARK: Edits

    private func decoded<T: Decodable>(_ ok: UInt32, as type: T.Type) throws -> T {
        guard ok == 1 else { throw failure() }
        return try JSONDecoder().decode(T.self, from: result())
    }

    /// The captions, cut every `wordsPerLine` words as the export cuts them, with
    /// times as shown (the caption offset applied).
    public func lines(_ t: Transcript, wordsPerLine: Int, offsetMs: Int) throws -> [CaptionLine] {
        let (ptr, len) = try put(json: t)
        return try decoded(
            oc_caption_lines(ptr, len, UInt32(wordsPerLine), Int32(offsetMs)), as: [CaptionLine].self)
    }

    /// The transcript as a subtitle file, whose cues are those same caption lines with the caption
    /// offset applied: the engine writes SubRip and WebVTT, as the server does.
    public func subtitles(
        _ t: Transcript, wordsPerLine: Int, offsetMs: Int, format: SubtitleFormat
    ) throws -> String {
        let (ptr, len) = try put(json: t)
        return try decoded(
            oc_subtitles(ptr, len, UInt32(wordsPerLine), Int32(offsetMs), format.rawValue),
            as: String.self)
    }

    /// Moves one edge of a word to `time` as shown, stopping at its neighbours. The
    /// returned transcript has unshifted times.
    public func retimeWord(
        _ t: Transcript, index: Int, edge: CaptionEdge, time: Double, offsetMs: Int
    ) throws -> Transcript {
        let (ptr, len) = try put(json: t)
        return try decoded(
            oc_retime_word(ptr, len, UInt32(index), UInt32(edge.rawValue), Float(time), Int32(offsetMs)),
            as: Transcript.self)
    }

    /// Sets the text of one word, keeping its timing. Empty text removes the word;
    /// text of several words is refused.
    public func setWord(_ t: Transcript, index: Int, text: String) throws -> Transcript {
        let (ptr, len) = try put(json: t)
        let (tp, tl) = put(text)
        return try decoded(oc_set_word(ptr, len, UInt32(index), tp, tl), as: Transcript.self)
    }

    /// Marks one word to stand out (set larger in every look), or clears the mark.
    public func emphasizeWord(_ t: Transcript, index: Int, on: Bool) throws -> Transcript {
        let (ptr, len) = try put(json: t)
        return try decoded(oc_emphasize_word(ptr, len, UInt32(index), on ? 1 : 0), as: Transcript.self)
    }

    /// Marks the word that carries each sentence, where one does and none is marked yet.
    public func emphasizeKeyWords(_ t: Transcript) throws -> Transcript {
        let (ptr, len) = try put(json: t)
        return try decoded(oc_auto_emphasize(ptr, len), as: Transcript.self)
    }

    /// Every run of the words `find`, whatever the punctuation around them and, unless `matchCase`, their case,
    /// replaced by the words `replacement` (`edit::replace_words`), each keeping the timing and punctuation of the word it
    /// stands for; none removes them. Also where each run replaced began (its first word's index among all of
    /// `t`'s). Throws when `find` has no word.
    public func replaceWords(
        _ t: Transcript, find: String, with replacement: String, matchCase: Bool = false
    ) throws -> (Transcript, at: [Int]) {
        struct Replaced: Decodable {
            let transcript: Transcript
            let at: [Int]
        }
        let (ptr, len) = try put(json: t)
        let (fp, fl) = put(find)
        let (wp, wl) = put(replacement)
        let replaced = try decoded(oc_replace_words(ptr, len, fp, fl, wp, wl, matchCase ? 1 : 0), as: Replaced.self)
        return (replaced.transcript, replaced.at)
    }

    /// The words a transducer model's pieces make, each ending no later than the next begins (the
    /// transcript crate's `tokens::words`, shipped in the engine library, which the server mirrors).
    public func words(from tokens: [SpeechToken]) throws -> [Word] {
        let (ptr, len) = try put(json: tokens)
        return try decoded(oc_words_from_tokens(ptr, len), as: [Word].self)
    }

    /// What a transcription is asked for: the languages, the language, the models that cover it and the
    /// recommended one (`choice::choose`, the web's too).
    public func transcriptionChoice(_ request: TranscriptionChoice.Request) throws -> TranscriptionChoice {
        let (ptr, len) = try put(json: request)
        return try decoded(oc_transcription_choice(ptr, len), as: TranscriptionChoice.self)
    }

    /// Words as a transcript's segments, numbered from 1, each ending at a sentence's end.
    public func segments(from words: [Word]) throws -> [TranscriptSegment] {
        let (ptr, len) = try put(json: words)
        return try decoded(oc_segments_from_words(ptr, len), as: [TranscriptSegment].self)
    }

    /// `t` with its words replaced by a subtitle file's (SRT or WebVTT), each cue timed across its
    /// words. Everything else, its duration (the video's length, past which cues are dropped)
    /// included, is `t`'s own. Throws for a file with no cues within the video.
    public func importSubtitles(_ t: Transcript, file: Data) throws -> Transcript {
        let (ptr, len) = try put(json: t)
        let (fp, fl) = put(file)
        return try decoded(oc_import_subtitles(ptr, len, fp, fl), as: Transcript.self)
    }

    /// `t` with each segment said another way: `lines` has the text of each segment in turn, in `t`'s
    /// language, its words timed across it by their length. Throws unless there is a line for every segment and a word among them.
    public func reword(_ t: Transcript, lines: [String]) throws -> Transcript {
        let (ptr, len) = try put(json: t)
        let (lp, ll) = try put(json: lines)
        return try decoded(oc_reword(ptr, len, lp, ll), as: Transcript.self)
    }

    /// `t` with its words in Japanese, Chinese or Thai regrouped into phrases, whatever the speech model made
    /// of them (a word a character, or a sentence in one). Other languages' words are kept.
    public func rephrase(_ t: Transcript) throws -> Transcript {
        let (ptr, len) = try put(json: t)
        return try decoded(oc_rephrase(ptr, len), as: Transcript.self)
    }

    /// The link that gives a preset to someone else: its name and the whole style, stored nowhere.
    public func link(for preset: SharedPreset) throws -> URL {
        let (ptr, len) = try put(json: preset)
        return try decoded(oc_preset_link(ptr, len), as: URL.self)
    }

    /// The preset a link holds, every value checked. Throws if it holds none this app can draw.
    public func preset(from link: URL) throws -> SharedPreset {
        let (ptr, len) = put(Data(link.absoluteString.utf8))
        return try decoded(oc_open_preset_link(ptr, len), as: SharedPreset.self)
    }

    /// How loud the voice is through `samples` (mono, at `sampleRate`), for the Pulse look: the
    /// engine's meter, fed a buffer at a time and finished for the transcript of the same audio.
    public func loudness(samples: [Float], sampleRate: Double, for t: Transcript) throws -> Loudness {
        let meter = oc_loudness_new(UInt32(sampleRate))
        let step = 1 << 20
        var at = 0
        while at < samples.count {
            let part = samples[at..<min(samples.count, at + step)]
            let bytes = part.withUnsafeBufferPointer { Array(UnsafeRawBufferPointer($0)) }
            let (ptr, len) = put(bytes)
            oc_loudness_push(meter, ptr, len)
            at += step
        }
        let (ptr, len) = try put(json: t)
        return try decoded(oc_loudness_finish(meter, ptr, len), as: Loudness.self)
    }

}

extension CaptionEngine {
    /// Makes `family` drawable: nothing to do for a bundled face, otherwise the font is
    /// fetched (once) and registered, the rule the server applies to an export, so both
    /// draw with the same file. Offline and uncached, the engine draws the default face.
    /// The fonts a transcript's scripts need that the engine does not bundle (Chinese, Japanese,
    /// Korean and other Asian scripts), by the engine's own rule: the same families the preview
    /// in the browser and the server's export ask for.
    public func fallbackFamilies(for transcript: Transcript) throws -> [String] {
        let (ptr, len) = try put(json: transcript)
        return try decoded(oc_fallback_fonts(ptr, len), as: [String].self)
    }

    /// Makes the style's font and those fallbacks available, and returns the fallbacks' names for
    /// the scene's `fallbackFonts`.
    public func ensureFonts(for transcript: Transcript, style: StyleConfig, cache: FontCache) async -> [String] {
        await ensureFont(style.font, cache: cache)
        let families = (try? fallbackFamilies(for: transcript)) ?? []
        for family in families { await ensureFont(family, cache: cache) }
        return families
    }

    public func ensureFont(_ family: String, cache: FontCache) async {
        guard !hasFont(family) else { return }
        if let failed = missingFonts[family], Date().timeIntervalSince(failed) < Self.fontRetryInterval { return }
        guard let data = await cache.data(for: family) else {
            missingFonts[family] = Date()
            return
        }
        missingFonts[family] = nil
        if !hasFont(family) { _ = addRequestedFont(family: family, data: data) }
    }
}
