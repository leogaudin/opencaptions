import CoreImage
import OpenCaptionsKit
import SwiftUI

/// What each preset looks like, drawn by the engine (the code that draws the preview and the
/// export, so a tile cannot disagree with the result) in the preset's own font and colours.
@MainActor @Observable
final class PresetPreviews {
    private(set) var images: [String: CGImage] = [:]
    /// One for every tile drawn: a context owns GPU resources and is meant to be kept.
    private static let context = CIContext()
    @ObservationIgnored private var loading = false

    /// Draws the tiles that are missing. Fonts a preset needs are fetched first (once).
    func load(_ presets: [Preset], fonts: FontCache, engine: CaptionEngine = .shared) async {
        // Another strip may be drawing (the built-in presets and the user's own load together): wait for
        // it rather than leave these tiles undrawn.
        while loading {
            guard !Task.isCancelled else { return }
            try? await Task.sleep(for: .milliseconds(100))
        }
        guard presets.contains(where: { images[$0.id] == nil }) else { return }
        loading = true
        defer { loading = false }
        let missing = presets.filter { images[$0.id] == nil }
        let drawn = await Self.draw(missing.map { ($0.id, $0.config) }, fonts: fonts, engine: engine)
        images.merge(drawn) { _, new in new }
    }

    /// Tiles for any looks, by id: the engine draws a sample caption in each, as it does the web's. `sample`
    /// draws the letters in the sample colours, as a blend's tile has them.
    static func draw(
        _ looks: [(id: String, config: StyleConfig)], sample: Bool = false, fonts: FontCache,
        engine: CaptionEngine = .shared
    ) async -> [String: CGImage] {
        // Downloaded side by side (and kept), then registered one after another.
        let families = Set(looks.map(\.config.font))
        await withTaskGroup(of: Void.self) { group in
            for family in families { group.addTask { _ = await fonts.data(for: family) } }
        }
        for family in families { await engine.ensureFont(family, cache: fonts) }
        let tiles = await engine.tiles(of: looks.map(\.config), sample: sample)
        var images: [String: CGImage] = [:]
        for (look, tile) in zip(looks, tiles) {
            images[look.id] = tile?.cgImage(using: context)
        }
        return images
    }
}
