import CoreImage
import Foundation

/// One engine frame: `width` x `height` x 4 bytes of straight-alpha RGBA.
public struct CaptionFrame: Equatable, Sendable {
    public var width: Int
    public var height: Int
    public var rgba: Data

    public init(width: Int, height: Int, rgba: Data) {
        self.width = width
        self.height = height
        self.rgba = rgba
    }

    /// The overlay as a Core Image image, ready to composite. The engine's frame is straight alpha, which
    /// a CGImage can say and raw bytes cannot: Core Image takes raw RGBA bytes as premultiplied, so it divided
    /// a half-clear pixel by its alpha to bring it into linear light and multiplied it back twice. Solid
    /// letters came through, but every glow, soft shadow and smoothed edge came out many times too bright,
    /// clipped in SDR and blown out over an HDR video.
    public var ciImage: CIImage {
        guard
            let provider = CGDataProvider(data: rgba as CFData),
            let image = CGImage(
                width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue), provider: provider,
                decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { return CIImage.empty() }
        return CIImage(cgImage: image)
    }
}

extension CaptionFrame {
    /// The overlay as a CGImage, premultiplied, for a layer to show.
    public func cgImage(using context: CIContext) -> CGImage? {
        context.createCGImage(ciImage, from: CGRect(x: 0, y: 0, width: width, height: height))
    }
}

extension CaptionFrame {
    /// How much brighter than reference white (the white of an SDR picture, 203 nits in PQ)
    /// captions are over an HDR video. Real footage has its diffuse whites (a wall, a sky, a shirt)
    /// at about one and a half times reference white, with highlights above: a caption at twice
    /// it was no brighter than the wall behind it and read as dim grey. At four times (about 800
    /// nits in PQ, the top of the range in HLG) it is the brightest thing in the picture.
    public static let hdrWhiteScale = 4.0

    /// The same for a saved HDR video, a little brighter: watched in Photos, captions at the
    /// preview's factor looked a touch dimmer than the preview (the preview's extended-range layer
    /// renders brighter than the player shows the file). Five times reference white is about 1000
    /// nits in PQ, the peak an HDR display is mastered for; HLG is at its top already and gains the
    /// little room it has left.
    public static let hdrExportWhiteScale = 5.0

    /// The overlay for an HDR video's preview: half-float, in extended linear sRGB, with its letters' white at
    /// `whiteScale`, which is `hdrWhiteScale` unless the screen has less room above white than that (a layer
    /// showing it must set `wantsExtendedDynamicRangeContent`), and its soft parts at their own brightness
    /// (`brightened`). A channel that goes past what the screen can show is cut off, which turns a colour
    /// that was bright into one that is only saturated.
    public func hdrCGImage(using context: CIContext, whiteScale: Double = hdrWhiteScale) -> CGImage? {
        context.createCGImage(
            ciImage.brightened(to: whiteScale), from: CGRect(x: 0, y: 0, width: width, height: height),
            format: .RGBAh, colorSpace: CGColorSpace(name: CGColorSpace.extendedLinearSRGB))
    }
}

extension CIImage {
    /// Premultiplied colour brightened by how solid each pixel is, in the context's linear working space: by
    /// `gain` where the caption is opaque (its letters), by `base` where it is nearly clear, and in between
    /// by the square of its alpha. A glow's and a shadow's soft parts stay as bright as over SDR (`base`):
    /// brightened as much as the letters, a glow's middle went to white, and its faint edges, whose 8-bit
    /// steps and stray hues are invisible at SDR brightness, showed as bands and fringes, like a picture
    /// compressed too hard.
    func brightened(to gain: Double, from base: Double = 1) -> CIImage {
        guard gain != base else { return scaled(by: gain) }
        // Each pixel's alpha as an opaque grey, squared: the share of the full gain it takes.
        let alpha = applyingFilter(
            "CIColorMatrix",
            parameters: [
                "inputRVector": CIVector(x: 0, y: 0, z: 0, w: 1),
                "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 1),
                "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 1),
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 1),
            ]
        ).cropped(to: extent)
        let share = alpha.applyingFilter("CIMultiplyCompositing", parameters: [kCIInputBackgroundImageKey: alpha])
        return scaled(by: gain).applyingFilter(
            "CIBlendWithMask",
            parameters: [kCIInputBackgroundImageKey: scaled(by: base), kCIInputMaskImageKey: share]
        ).cropped(to: extent)
    }

    /// Premultiplied colour scaled by `gain` (alpha unchanged), in the context's linear working space.
    func scaled(by gain: Double) -> CIImage {
        guard gain != 1 else { return self }
        return applyingFilter(
            "CIColorMatrix",
            parameters: [
                "inputRVector": CIVector(x: gain, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: gain, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: gain, w: 0),
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
            ])
    }
}
