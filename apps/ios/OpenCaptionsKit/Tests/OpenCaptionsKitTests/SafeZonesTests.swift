import Foundation
import Testing
@testable import OpenCaptionsKit

struct SafeZonesTests {
    let zones = try! SafeZones.load(from: Repo.root.appendingPathComponent("apps/web/src/lib/safeZones.json"))

    @Test func aVerticalVideoHasTheAppsZonesAndAWideOneNone() {
        #expect(zones.zones(forRatio: 1080.0 / 1920).map(\.name) == ["top", "bottom", "buttons"])
        #expect(zones.zones(forRatio: 1920.0 / 1080).isEmpty)
        #expect(zones.zones(forRatio: 1).isEmpty, "a square video is not one the apps crop to their layout")
        #expect(zones.zones(forRatio: 0).isEmpty)
    }

    @Test func aNewVerticalVideosCaptionsStartAboveTheBottomZoneAndOthersAsTheyAre() throws {
        let style = try Repo.defaultStyle()
        let raised = zones.startingStyle(style, width: 1080, height: 1920)
        #expect(raised.positionY == zones.captionY)
        #expect(zones.captionY < zones.zones.first { $0.name == "bottom" }!.y)
        var rest = raised
        rest.positionY = style.positionY
        #expect(rest == style, "only the place changes")
        #expect(zones.startingStyle(style, width: 1920, height: 1080) == style)
        #expect(zones.startingStyle(style, width: nil, height: 1920) == style)
    }

    @Test func everyZoneIsInsideTheFrame() {
        for z in zones.zones {
            #expect(z.x >= 0 && z.y >= 0 && z.x + z.w <= 1 && z.y + z.h <= 1, "\(z.name)")
        }
    }
}
