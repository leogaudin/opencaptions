import CoreImage
import Foundation
import Metal
import QuartzCore
import Testing
@testable import OpenCaptionsKit

/// The export lays captions as the server's FFmpeg and the browsers do: in gamma-encoded sRGB, held to the
/// cases the engine's testdata gives every host. So does the preview, a layer with a compositing filter.
struct BlendTests {
    private struct Cases: Decodable {
        struct Case: Decodable {
            let blend: CaptionBlend
            let video: [Int]
            let caption: [Int]
            let expected: [Int]
        }
        let cases: [Case]
    }

    private let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
    private let context = CIContext(options: [.workingFormat: CIFormat.RGBA8, .cacheIntermediates: false])
    private let rect = CGRect(x: 0, y: 0, width: 4, height: 4)

    /// A frame of `caption` (straight RGBA, as the engine hands it over) laid over `video` (opaque RGB).
    private func laid(_ caption: [Int], over video: [Int], blend: CaptionBlend) -> [Int] {
        let picture = CIImage(
            color: CIColor(
                red: CGFloat(video[0]) / 255, green: CGFloat(video[1]) / 255, blue: CGFloat(video[2]) / 255,
                colorSpace: srgb)!
        ).cropped(to: rect)
        let frame = CaptionFrame(width: 4, height: 4, rgba: Data(Array(repeating: caption.map(UInt8.init), count: 16).joined()))
        var out = [UInt8](repeating: 0, count: 4)
        context.render(
            frame.ciImage.laid(over: picture, blend: blend), toBitmap: &out, rowBytes: 4,
            bounds: CGRect(x: 1, y: 1, width: 1, height: 1), format: .RGBA8, colorSpace: srgb)
        return out.prefix(3).map(Int.init)
    }

    @Test func everyBlendIsWhatTheSharedCasesSay() throws {
        let doc = try Repo.shared("blends.json", as: Cases.self)
        #expect(Set(doc.cases.map(\.blend)) == Set(CaptionBlend.allCases.filter { $0 != .normal }))
        for c in doc.cases {
            let got = laid(c.caption, over: c.video, blend: c.blend)
            #expect(zip(got, c.expected).allSatisfy { abs($0 - $1) <= 2 }, "\(c.blend) \(c.video) \(c.caption): \(got)")
        }
    }

    /// `caption` laid over `video` as the preview lays it: a layer over the video's, with the blend's
    /// compositing filter, drawn by Core Animation.
    private func previewed(_ caption: [Int], over video: [Int], blend: CaptionBlend, device: MTLDevice) throws -> [Int] {
        let size = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 4, height: 4, mipmapped: false)
        size.usage = [.renderTarget, .shaderRead]
        size.storageMode = .managed
        let texture = try #require(device.makeTexture(descriptor: size))
        let colour = { (c: [Int]) in
            CGColor(
                srgbRed: CGFloat(c[0]) / 255, green: CGFloat(c[1]) / 255, blue: CGFloat(c[2]) / 255,
                alpha: c.count > 3 ? CGFloat(c[3]) / 255 : 1)
        }
        let root = CALayer()
        root.frame = rect
        for (c, filter) in [(video, nil), (caption, blend.compositingFilter)] {
            let layer = CALayer()
            layer.frame = rect
            layer.backgroundColor = colour(c)
            layer.compositingFilter = filter
            root.addSublayer(layer)
        }
        // Committed before the renderer takes the tree, and again once it has it: an uncommitted tree
        // draws nothing.
        CATransaction.flush()
        // On the queue the pixels are read back on, so the reading waits for the drawing.
        let queue = try #require(device.makeCommandQueue())
        let renderer = CARenderer(
            mtlTexture: texture, options: [kCARendererColorSpace: srgb, kCARendererMetalCommandQueue: queue])
        renderer.layer = root
        renderer.bounds = rect
        CATransaction.flush()
        renderer.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil)
        renderer.addUpdate(rect)
        renderer.render()
        renderer.endFrame()
        let commands = try #require(queue.makeCommandBuffer())
        let blit = try #require(commands.makeBlitCommandEncoder())
        blit.synchronize(resource: texture)
        blit.endEncoding()
        commands.commit()
        commands.waitUntilCompleted()
        var bgra = [UInt8](repeating: 0, count: 4)
        texture.getBytes(&bgra, bytesPerRow: 16, from: MTLRegionMake2D(1, 1, 1, 1), mipmapLevel: 0)
        return [Int(bgra[2]), Int(bgra[1]), Int(bgra[0])]
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil, "Core Animation draws offscreen with Metal"))
    func thePreviewBlendsAsTheExportDoes() throws {
        let device = try #require(MTLCreateSystemDefaultDevice())
        for c in try Repo.shared("blends.json", as: Cases.self).cases {
            let got = try previewed(c.caption, over: c.video, blend: c.blend, device: device)
            #expect(zip(got, c.expected).allSatisfy { abs($0 - $1) <= 3 }, "\(c.blend) \(c.video) \(c.caption): \(got)")
        }
    }

    @Test func aHalfCoveredBlackOverWhiteIsHalfGreyAsInThePreview() {
        // In linear light it would be three quarters white: boxes and shadows lighter than previewed.
        let got = laid([0, 0, 0, 128], over: [255, 255, 255], blend: .normal)
        #expect(got.allSatisfy { abs($0 - 127) <= 1 }, "\(got)")
    }

    @Test func aLayerNamesEachBlendAsCoreImageDoes() {
        #expect(CaptionBlend.normal.compositingFilter == nil)
        #expect(CaptionBlend.colorDodge.compositingFilter == "colorDodgeBlendMode")
        for blend in CaptionBlend.allCases { #expect(CIFilter(name: blend.coreImageFilter) != nil, "\(blend)") }
    }
}
