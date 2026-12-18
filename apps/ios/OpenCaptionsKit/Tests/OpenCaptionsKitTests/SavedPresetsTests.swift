import Foundation
import Testing
@testable import OpenCaptionsKit

@MainActor
struct SavedPresetsTests {
    let file = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
        .appendingPathComponent("Presets.json")

    @Test func aSavedPresetIsListedFirstAndKeptAcrossLaunches() throws {
        var style = try Repo.defaultStyle()
        let presets = SavedPresets(file: file)
        try presets.save(name: "Brand", config: style)
        style.font = "Inter"
        let second = try presets.save(name: "  Podcast  ", config: style)
        #expect(second.name == "Podcast")
        #expect(second.id.hasPrefix(SavedPresets.idPrefix))
        #expect(presets.presets.map(\.name) == ["Podcast", "Brand"])

        let reopened = SavedPresets(file: file)
        #expect(reopened.presets == presets.presets)
        #expect(reopened.presets.first?.config.font == "Inter")
    }

    @Test func aDeletedPresetIsGoneFromTheFileToo() throws {
        let presets = SavedPresets(file: file)
        let kept = try presets.save(name: "Keep", config: try Repo.defaultStyle())
        let gone = try presets.save(name: "Gone", config: try Repo.defaultStyle())
        try presets.delete(id: gone.id)
        #expect(presets.presets == [kept])
        #expect(SavedPresets(file: file).presets == [kept])
    }

    @Test func aPresetNeedsANameAndTheListHasABound() throws {
        let presets = SavedPresets(file: file)
        #expect(throws: SavedPresets.Failure.emptyName) { try presets.save(name: "   ", config: try Repo.defaultStyle()) }
        for n in 0..<SavedPresets.limit { try presets.save(name: "\(n)", config: try Repo.defaultStyle()) }
        #expect(throws: SavedPresets.Failure.full) { try presets.save(name: "one more", config: try Repo.defaultStyle()) }
    }
}
