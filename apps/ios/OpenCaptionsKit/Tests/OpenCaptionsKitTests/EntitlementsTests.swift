import Foundation
import Testing
@testable import OpenCaptionsKit

@Suite struct EntitlementsTests {
    func project(width: Int, height: Int, fps: Double, hdr: HDRTransfer? = nil) throws -> Project {
        Project(
            title: "x", transcript: try Repo.transcript(), styleConfig: try Repo.defaultStyle(), videoWidth: width,
            videoHeight: height, videoFps: fps, videoDuration: 10, hdrTransfer: hdr)
    }

    @Test func severalVideosInOneGoArePro() {
        #expect(Entitlements.free.locksBatch && !Entitlements.pro.locksBatch)
    }

    @Test func aFreeSaveIsBroughtWithin1080pAnd30fpsWithoutHDRAndIsMarked() throws {
        let big = try project(width: 2160, height: 3840, fps: 60, hdr: .hlg)
        let asked = ExportOptions(codec: .hevc, resolution: .original, keepHDR: true, frameRate: .fps60)
        let free = Entitlements.free.limit(asked, for: big)
        #expect(free.resolution == .p1080 && free.frameRate == .fps30 && !free.keepHDR)
        #expect(free.codec == .hevc, "what is not limited stays")
        #expect(free.watermark == Entitlements.watermarkText)
        let pro = Entitlements.pro.limit(asked, for: big)
        #expect(pro.resolution == .original && pro.frameRate == .fps60 && pro.keepHDR && pro.watermark == nil)
    }

    @Test func aFreeSaveOfAnOrdinaryVideoIsLeftAloneExceptForTheMark() throws {
        let p = try project(width: 1080, height: 1920, fps: 30)
        let free = Entitlements.free.limit(ExportOptions(), for: p)
        #expect(free.resolution == .original && free.frameRate == .original && free.keepHDR)
        #expect(free.watermark != nil)
    }

    @Test func theSourcesOwnFrameRateIsLockedWhenAbove30AndTheSizeWhenAbove1080p() throws {
        let p = try project(width: 1080, height: 1920, fps: 60)
        #expect(Entitlements.free.locks(frameRate: .original, for: p), "a 60 fps source as it is")
        #expect(Entitlements.free.locks(frameRate: .fps60, for: p))
        #expect(!Entitlements.free.locks(frameRate: .fps30, for: p))
        let uhd = try project(width: 3840, height: 2160, fps: 24)
        #expect(Entitlements.free.locks(resolution: .original, for: uhd))
        #expect(!Entitlements.free.locks(resolution: .p1080, for: uhd))
        #expect(!Entitlements.free.locks(resolution: .original, for: try project(width: 1920, height: 1080, fps: 24)))
        #expect(!Entitlements.pro.locks(resolution: .original, for: uhd))
        #expect(Entitlements.free.limit(ExportOptions(), for: uhd).outputSize(width: 3840, height: 2160) == (1920, 1080))
    }

    @Test func presetsSayWhichArePro() throws {
        let presets = try Presets.load(from: Repo.presets)
        #expect(presets.first?.pro == false, "the default is free")
        #expect(presets.contains { $0.pro } && presets.contains { !$0.pro })
        let pro = try #require(presets.first { $0.pro })
        #expect(Entitlements.free.locks(preset: pro) && !Entitlements.pro.locks(preset: pro))
        let again = try JSONDecoder().decode([Preset].self, from: JSONEncoder().encode(presets))
        #expect(again == presets)
    }

    /// Every Pro preset can be sent as a link; opening one must not unlock it.
    @Test func aProLookSavedAsOnesOwnIsStillPro() throws {
        let presets = try Presets.load(from: Repo.presets)
        for preset in presets {
            var config = preset.config
            config.positionY = 0.3
            let saved = Preset(id: SavedPresets.idPrefix + "1", name: "Mine", config: config)
            #expect(Entitlements.free.locks(saved: saved, among: presets) == preset.pro, "\(preset.name)")
            #expect(!Entitlements.pro.locks(saved: saved, among: presets))
        }
        var blended = try Repo.defaultStyle()
        blended.blend = .screen
        #expect(Entitlements.free.locks(saved: Preset(id: "saved:2", name: "Blend", config: blended), among: presets))
    }

    /// A Pro look can be tried by anyone: what it was changed to since is still Pro, until a free one replaces it.
    @Test func aProStyleOnAProjectIsLockedForAFreeSaveHoweverItWasChanged() throws {
        var p = try project(width: 1080, height: 1920, fps: 30)
        #expect(!Entitlements.free.locks(styleOf: p))
        p.isProStyle = true
        p.styleConfig.textColor = "#123456"
        #expect(Entitlements.free.locks(styleOf: p) && !Entitlements.pro.locks(styleOf: p))
        let again = try Project.decoder.decode(Project.self, from: Project.encoder.encode(p))
        #expect(again.isProStyle, "kept with the project")
        p.isProStyle = false
        #expect(!Entitlements.free.locks(styleOf: p))
        p.styleConfig.blend = .screen
        #expect(Entitlements.free.locks(styleOf: p), "a blend is Pro whatever the look")
        let changed = Preset(id: "saved:3", name: "Mine", config: try Repo.defaultStyle(), pro: true)
        #expect(Entitlements.free.locks(saved: changed, among: []), "saved while trying")
    }

    @Test func aProjectFromBeforeProStylesCouldBeTriedStillOpens() throws {
        let p = try project(width: 1080, height: 1920, fps: 30)
        var json = try #require(try JSONSerialization.jsonObject(with: Project.encoder.encode(p)) as? [String: Any])
        json["pro_style"] = nil
        let old = try Project.decoder.decode(Project.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(!old.isProStyle && old.styleConfig == p.styleConfig && old.title == p.title)
    }

    @Test func aMarkedSaveIsAnotherFile() throws {
        let p = try project(width: 1080, height: 1920, fps: 30)
        #expect(ExportKey.hash(for: p, options: ExportOptions()) != ExportKey.hash(for: p, options: ExportOptions(watermark: "x")))
    }
}
