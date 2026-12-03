import AVFoundation
import CoreImage
import CoreMedia
import Foundation
import Testing
@testable import OpenCaptionsKit

/// An HDR source stays HDR, and the captions sit near the top of its range, brighter than the picture's own whites.
extension EngineSuites {
    @Suite struct HDRExportTests {
        let fonts = FontCache(directory: FileManager.default.temporaryDirectory.appendingPathComponent("oc-fonts"))

        func fixture(_ name: String) -> URL {
            Bundle.module.url(forResource: name, withExtension: "mov", subdirectory: "Fixtures")!
        }

        func project(from clip: URL, store: ProjectStore) async throws -> Project {
            try await CaptionEngine.shared.registerBundledFonts(in: Repo.fonts)
            var p = try await store.importVideo(from: clip, title: "hdr", style: Repo.defaultStyle())
            p.transcript = Transcript(
                language: "en", languageDetection: .manual, duration: 1,
                segments: [
                    TranscriptSegment(
                        id: "a", words: [Word(text: "HELLO", start: 0, end: 1)], start: 0, end: 1, text: "HELLO")
                ])
            // Plain white text, fully opaque while spoken: the brightest thing in the caption.
            p.styleConfig.background = .none
            p.styleConfig.animation = .wordFade
            p.styleConfig.textColor = "#FFFFFF"
            p.styleConfig.strokeWidth = 0
            p.styleConfig.shadowBlur = 0
            p.styleConfig.fontSize = 140
            return p
        }

        func store() -> ProjectStore {
            ProjectStore(root: FileManager.default.temporaryDirectory.appendingPathComponent("oc-\(UUID().uuidString)"))
        }

        /// The brightest luma in a block of any frame, as a code value of `bits` (10, or 8 for an SDR file): the
        /// caption fades in, so the first frame is not its brightest.
        func peakLuma(_ url: URL, rows: Range<Int>, columns: Range<Int>, bits: Int = 10) async throws -> Int {
            let asset = AVURLAsset(url: url)
            let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
            let reader = try AVAssetReader(asset: asset)
            let format = bits == 10 ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
            let output = AVAssetReaderTrackOutput(
                track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: format])
            reader.add(output)
            reader.startReading()
            var peak = 0
            while let sample = output.copyNextSampleBuffer() {
                let buffer = try #require(CMSampleBufferGetImageBuffer(sample))
                CVPixelBufferLockBaseAddress(buffer, .readOnly)
                defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
                let stride = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
                let base = CVPixelBufferGetBaseAddressOfPlane(buffer, 0)!
                for y in rows {
                    for x in columns {
                        let value = bits == 10
                            ? Int(base.advanced(by: y * stride + x * 2).loadUnaligned(as: UInt16.self) >> 6)  // stored left-aligned
                            : Int(base.advanced(by: y * stride + x).load(as: UInt8.self))
                        peak = max(peak, value)
                    }
                }
            }
            return peak
        }

        @Test(arguments: [("hlg", HDRTransfer.hlg), ("pq", HDRTransfer.pq)])
        func anHDRSourceCanBeSavedAsAnOrdinarySDRVideo(name: String, transfer: HDRTransfer) async throws {
            let store = store()
            let p = try await project(from: fixture(name), store: store)
            #expect(p.hdrTransfer == transfer)
            let options = ExportOptions(codec: .h264, keepHDR: false)
            let url = try await CaptionExporter(fonts: fonts).export(
                project: p, source: store.sourceURL(for: p.id)!,
                in: FileManager.default.temporaryDirectory.appendingPathComponent("oc-\(UUID())"), options: options,
                progress: { _ in })
            let info = try await VideoProbe.probe(url)
            #expect(info.hdr == nil, "an SDR file")
            #expect((info.width, info.height) == (270, 480))
            let track = try #require(try await AVURLAsset(url: url).loadTracks(withMediaType: .video).first)
            let format = try #require(try await track.load(.formatDescriptions).first)
            #expect(CMFormatDescriptionGetMediaSubType(format) == kCMVideoCodecType_H264)
            // White captions are white in SDR (video-range luma tops out at 235), over a picture that
            // is darker than them and still there.
            let caption = try await peakLuma(url, rows: 380..<430, columns: 30..<240, bits: 8)
            let corner = try await peakLuma(url, rows: 10..<20, columns: 10..<20, bits: 8)
            #expect(caption > 200, "caption luma \(caption)")
            #expect(corner < caption - 40, "the picture is not blown out: corner \(corner)")
        }

        /// Over an HDR video the letters go to four times SDR white, but a glow's or a shadow's soft parts keep
        /// about the brightness they have over SDR: brightened as much, they turned to banded, fringed blotches.
        @Test func onlyTheSolidPartsOfACaptionAreBrightenedForHDR() {
            // Opaque white, then white a tenth opaque (premultiplied, in linear light, a tenth).
            let frame = CaptionFrame(width: 2, height: 1, rgba: Data([255, 255, 255, 255, 255, 255, 255, 26]))
            let linear = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!
            let context = CIContext(options: [.workingColorSpace: linear])
            var px = [Float](repeating: 0, count: 8)
            context.render(
                frame.ciImage.brightened(to: CaptionFrame.hdrWhiteScale), toBitmap: &px, rowBytes: 2 * 16,
                bounds: CGRect(x: 0, y: 0, width: 2, height: 1), format: .RGBAf, colorSpace: linear)
            #expect(abs(px[0] - Float(CaptionFrame.hdrWhiteScale)) < 0.05)
            #expect(px[4] > 0.09 && px[4] < 0.12, "the faint pixel was brightened to \(px[4])")
        }

        @Test func theOptionsDecideTheFormatAndTheNameButNeverGiveHDRToH264() throws {
            var p = Project(
                title: "x", transcript: try Repo.transcript(), styleConfig: try Repo.defaultStyle(), videoWidth: 1080,
                videoHeight: 1920, videoFps: 30, videoDuration: 10)
            // An SDR project: the codec is the user's.
            #expect(ExportOptions(codec: .hevc).plan(for: p) == .init(transfer: nil, codec: .hevc, blend: .normal))
            #expect(ExportOptions().plan(for: p) == .init(transfer: nil, codec: .h264, blend: .normal))
            // An HDR one kept as HDR is HEVC whatever codec was chosen, and SDR when asked.
            p.hdrTransfer = .hlg
            #expect(ExportOptions(codec: .h264).plan(for: p) == .init(transfer: .hlg, codec: .hevc, blend: .normal))
            #expect(ExportOptions(codec: .h264, keepHDR: false).plan(for: p) == .init(transfer: nil, codec: .h264, blend: .normal))
            let names = [
                ExportOptions(), ExportOptions(codec: .hevc, keepHDR: false), ExportOptions(frameRate: .fps30),
                ExportOptions(resolution: .p720), ExportOptions(keepHDR: false),
            ].map { ExportKey.hash(for: p, options: $0) }
            #expect(Set(names).count == names.count, "each choice is a different file")
            // Green is never HDR, and is its own file.
            #expect(ExportOptions(background: .green).plan(for: p) == .init(transfer: nil, codec: .h264, blend: .normal))
            #expect(ExportKey.hash(for: p, options: ExportOptions(background: .green)) != ExportKey.hash(for: p, options: ExportOptions()))
            // A look that blends is laid in SDR, as the server lays it; over green, or with the mark, it is not blended.
            p.styleConfig.blend = .difference
            #expect(ExportOptions(codec: .h264).plan(for: p) == .init(transfer: nil, codec: .h264, blend: .difference))
            #expect(ExportOptions(background: .green).plan(for: p).blend == .normal)
            #expect(ExportOptions(background: .transparent).plan(for: p) == .init(transfer: nil, codec: .hevc, blend: .normal, alpha: true))
            #expect(ExportOptions(watermark: "Made with OpenCaptions").plan(for: p).blend == .normal, "a blend could hide the mark")
            p.styleConfig.blend = .normal
            // A choice that changes nothing for this source does not make another file: codec is moot in HDR.
            #expect(ExportKey.hash(for: p, options: ExportOptions(codec: .h264)) == ExportKey.hash(for: p, options: ExportOptions(codec: .hevc)))
        }

        private struct Sizes: Decodable {
            struct Case: Decodable {
                let name: String
                let source: [Double]
                let resolution: String
                let expected: [Int]
            }
            let cases: [Case]
        }

        @Test func anySizeCanBeAskedForAndIsAlwaysEvenAsTheServerHasIt() throws {
            for c in try Repo.shared("output-sizes.json", as: Sizes.self).cases {
                let resolution = try #require(ExportOptions.Resolution(rawValue: c.resolution == "original" ? "original" : "p\(c.resolution)"))
                let size = ExportOptions(resolution: resolution).outputSize(width: Int(c.source[0]), height: Int(c.source[1]))
                #expect([size.width, size.height] == Array(c.expected.prefix(2)), "\(c.name)")
            }
            // Smallest first, the video's own size (.original) in its place among the others.
            #expect(ExportOptions.Resolution.available(forShortSide: 1080) == [.p720, .original, .p2160])
            #expect(ExportOptions.Resolution.available(forShortSide: 2160) == [.p720, .p1080, .original])
            #expect(ExportOptions.Resolution.available(forShortSide: 144) == [.original, .p720, .p1080, .p2160])
            #expect(ExportOptions.Resolution.available(forShortSide: 1440) == [.p720, .p1080, .original, .p2160])
        }

        @Test func theEstimateFollowsCodecSizeAndFrameRate() throws {
            let p = Project(
                title: "x", transcript: nil, styleConfig: try Repo.defaultStyle(), videoWidth: 1080, videoHeight: 1920,
                videoFps: 60, videoDuration: 10)
            let full = try #require(ExportOptions().estimatedBytes(for: p))
            #expect(full > 40_000_000 && full < 48_000_000, "35 Mbit/s for ten seconds: \(full)")
            #expect(try #require(ExportOptions(codec: .hevc).estimatedBytes(for: p)) < full)
            #expect(try #require(ExportOptions(resolution: .p720).estimatedBytes(for: p)) < full)
            #expect(try #require(ExportOptions(frameRate: .fps30).estimatedBytes(for: p)) < full)
            #expect(ExportOptions().estimatedBytes(for: Project(title: "n", styleConfig: try Repo.defaultStyle())) == nil)
        }

        @Test func anSDRSourceStillMakesAnSDRFile() async throws {
            let store = store()
            let clip = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).mov")
            try await SampleVideo.write(to: clip, width: 270, height: 480, seconds: 1, fps: 10)
            let p = try await project(from: clip, store: store)
            #expect(p.hdrTransfer == nil)
            let url = try await CaptionExporter(fonts: fonts).export(
                project: p, source: store.sourceURL(for: p.id)!,
                in: FileManager.default.temporaryDirectory.appendingPathComponent("oc-\(UUID())"), progress: { _ in })
            #expect(try await VideoProbe.probe(url).hdr == nil)
            let track = try #require(try await AVURLAsset(url: url).loadTracks(withMediaType: .video).first)
            let format = try #require(try await track.load(.formatDescriptions).first)
            #expect(CMFormatDescriptionGetMediaSubType(format) == kCMVideoCodecType_H264)
        }

        @Test func theExportKeyKnowsTheFormat() throws {
            var p = Project(title: "x", transcript: try Repo.transcript(), styleConfig: try Repo.defaultStyle())
            let sdr = ExportKey.hash(for: p)
            p.hdrTransfer = .hlg
            let hlg = ExportKey.hash(for: p)
            p.hdrTransfer = .pq
            let pq = ExportKey.hash(for: p)
            #expect(Set([sdr, hlg, pq]).count == 3)
        }
    }
}
