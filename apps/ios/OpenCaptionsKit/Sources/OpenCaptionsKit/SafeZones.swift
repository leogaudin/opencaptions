import Foundation

/// Where Instagram Reels, TikTok and YouTube Shorts lay their own text and buttons over a vertical
/// video: `safeZones.json`, shared with the web app, which shades the same zones over its preview.
public struct SafeZones: Decodable, Sendable, Equatable {
    public struct Zone: Decodable, Sendable, Equatable {
        public let name: String
        /// Shares of the frame, from its top left.
        public let x, y, w, h: Double
    }

    /// The widest video (width / height) the zones apply to.
    public let maxRatio: Double
    public let zones: [Zone]

    private enum CodingKeys: String, CodingKey {
        case maxRatio = "max_ratio"
        case zones
    }

    /// The zones over a video of `width` / `height`: none for one that is not vertical.
    public func zones(forRatio ratio: Double) -> [Zone] {
        ratio > 0 && ratio <= maxRatio ? zones : []
    }

    public static func load(from url: URL) throws -> SafeZones {
        try JSONDecoder().decode(SafeZones.self, from: Data(contentsOf: url))
    }

    /// The zones bundled with the app; none if the file is missing.
    public static func builtin(in bundle: Bundle = .main) -> SafeZones {
        guard let url = bundle.url(forResource: "safeZones", withExtension: "json"),
              let zones = try? load(from: url)
        else { return SafeZones(maxRatio: 0, zones: []) }
        return zones
    }
}
