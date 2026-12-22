import Foundation
import Testing
@testable import OpenCaptionsKit

struct SharedPresetTests {
    @Test func aLinkGivesBackThePresetItWasMadeFrom() async throws {
        var style = try Repo.defaultStyle()
        style.font = "Bebas Neue"
        style.positionY = 0.8
        style.highlightColors = ["#4FD1FF", "#FF0000"]
        let made = SharedPreset(name: "Été 🎧", config: style)
        let link = try await CaptionEngine.shared.link(for: made)
        #expect(link.absoluteString.hasPrefix("https://opencaptions.app/preset/#"))

        // The page opens the app with the same code, under the app's own scheme.
        let opened = try #require(URL(string: "opencaptions://preset#\(link.fragment ?? "")"))
        #expect(SharedPreset.isLink(opened))
        #expect(try await CaptionEngine.shared.preset(from: opened) == made)
    }

    @Test func everyBuiltInPresetCanBeShared() async throws {
        for preset in try Presets.load(from: Repo.presets) {
            let made = SharedPreset(name: preset.name, config: preset.config)
            let link = try await CaptionEngine.shared.link(for: made)
            #expect(try await CaptionEngine.shared.preset(from: link) == made, "\(preset.name)")
        }
    }

    @Test func aLinkThatHoldsNoPresetIsRefused() async throws {
        let broken = try #require(URL(string: "opencaptions://preset#bm90IGEgcHJlc2V0"))
        await #expect(throws: (any Error).self) { try await CaptionEngine.shared.preset(from: broken) }
        #expect(!SharedPreset.isLink(try #require(URL(string: "opencaptions://connect?url=a&key=b"))))
    }
}
