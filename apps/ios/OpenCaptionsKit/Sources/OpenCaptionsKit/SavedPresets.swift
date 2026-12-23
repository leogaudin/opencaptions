import Foundation
import Observation

/// A preset someone shared, as its link holds it (`CaptionEngine.preset(from:)`).
public struct SharedPreset: Codable, Equatable, Sendable {
    public var name: String
    public var config: StyleConfig

    public init(name: String, config: StyleConfig) {
        self.name = name
        self.config = config
    }

    /// Whether a link opened with the app is a preset's: `opencaptions://preset#…`, as the page at
    /// opencaptions.app/preset opens it.
    public static func isLink(_ link: URL) -> Bool {
        link.scheme == "opencaptions" && link.host == "preset"
    }
}

/// The user's own presets: a style saved under a name, to apply again to any video, kept in a file on
/// this device. They are `Preset`s, so they show, draw and apply exactly as the built-in ones do
/// (applying keeps where the caption is, its size and the words per line: `EditorModel.apply`). The web
/// keeps its users' presets on the server (`/api/v1/looks`); this app has no account to keep them with.
@MainActor @Observable
public final class SavedPresets {
    /// Newest first.
    public private(set) var presets: [Preset] = []
    /// Enough for anyone's own collection; the server holds the same bound.
    public static let limit = 100
    /// Ids carry this prefix, so a saved preset can never take a built-in one's id.
    public nonisolated static let idPrefix = "saved:"
    private let file: URL

    public enum Failure: Error, Equatable { case emptyName, full }

    public init(file: URL) {
        self.file = file
        if let data = try? Data(contentsOf: file) {
            presets = (try? JSONDecoder().decode([Preset].self, from: data)) ?? []
        }
    }

    /// Keeps `config` under `name` (trimmed, at most 60 characters), first in the list. `pro` says it was made
    /// from a Pro look.
    @discardableResult
    public func save(name: String, config: StyleConfig, pro: Bool = false) throws -> Preset {
        let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
        guard !trimmed.isEmpty else { throw Failure.emptyName }
        guard presets.count < Self.limit else { throw Failure.full }
        let preset = Preset(id: Self.idPrefix + UUID().uuidString, name: trimmed, config: config, pro: pro)
        try write([preset] + presets)
        return preset
    }

    public func delete(id: String) throws {
        try write(presets.filter { $0.id != id })
    }

    /// Written whole, atomically, before the list changes: what is shown is what is on disk.
    private func write(_ next: [Preset]) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(next).write(to: file, options: .atomic)
        presets = next
    }
}
