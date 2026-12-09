import CoreImage
import Foundation
import Testing
@testable import OpenCaptionsKit

/// The engine holds one scene per process, so these must not interleave.
extension EngineSuites {
    @Suite struct CaptionEngineTests {
        let engine = CaptionEngine.shared

        func scene(wordsPerLine: Int = 3, offsetMs: Int = 0) async throws {
            var style = try Repo.defaultStyle()
            style.wordsPerLine = wordsPerLine
            try await engine.registerBundledFonts(in: Repo.fonts)
            try await engine.setScene(
                transcript: Repo.transcript(), style: style, width: 270, height: 480,
                captionOffsetMs: offsetMs)
        }

        @Test func tilesDrawEachStyleAndLeaveTheSceneInUseAlone() async throws {
            try await scene()
            let before = try #require(await engine.render(at: 1.0))
            let plain = try Repo.defaultStyle()
            var red = plain
            red.highlightColors = ["#FF0000"]
            let frames = await engine.tiles(of: [plain, red])
            #expect(frames.count == 2)
            let (a, b) = (try #require(frames[0]), try #require(frames[1]))
            #expect(a.width == 360 && a.height == 200)
            #expect(a.rgba != b.rgba, "different styles draw differently")
            #expect(a.rgba.contains { $0 != 0 }, "something is drawn")
            // The editor's scene was never touched: the same time is unchanged since its last frame,
            // and it still has its caption showing.
            #expect(await engine.render(at: 1.0) == nil)
            #expect(await engine.activeCaption() != nil)
            #expect(before.width == 270)
        }

        @Test func aWordIsReplacedEverywhereKeepingItsTiming() async throws {
            let t = try Repo.transcript()
            let first = try #require(t.segments.first?.words.first)
            let (out, at) = try await engine.replaceWords(t, find: first.text.uppercased(), with: "Zebra")
            #expect(at.first == 0)
            let replaced = try #require(out.segments.first?.words.first)
            #expect(replaced.text.contains("Zebra") && replaced.start == first.start && replaced.end == first.end)
            await #expect(throws: (any Error).self) { try await engine.replaceWords(t, find: " ", with: "x") }
        }

        @Test func theVoicesLoudnessIsMeasuredAndKeptWithTheTranscript() async throws {
            let transcript = try Repo.transcript()
            // Two seconds of a spoken-pitch tone at 16 kHz.
            let samples = (0..<32_000).map { Float(0.3 * sin(Double($0) * 2 * .pi * 300 / 16_000)) }
            let loudness = try await engine.loudness(samples: samples, sampleRate: 16_000, for: transcript)
            #expect(loudness.rate == 60)
            #expect(Data(base64Encoded: loudness.values)?.count == 120)
            var measured = transcript
            measured.loudness = loudness
            let back = try JSONDecoder().decode(Transcript.self, from: JSONEncoder().encode(measured))
            #expect(back.loudness == loudness, "it survives saving the project")
        }

        @Test func aTileOfALeftAlignedLookIsDrawnCentredAtOneSize() async throws {
            let centred = try Repo.defaultStyle()
            var left = centred
            left.align = .left
            left.positionX = 0.06
            left.fontSize = 120
            let frames = await engine.tiles(of: [centred, left])
            #expect(try #require(frames[0]).rgba == (try #require(frames[1])).rgba, "a tile is not held by an edge")
        }

        @Test func everyPresetDrawsAndEachIsADifferentLook() async throws {
            try await engine.registerBundledFonts(in: Repo.fonts)
            let presets = try Presets.load(from: Repo.presets)
            let frames = await engine.tiles(of: presets.map(\.config))
            #expect(frames.count == presets.count)
            for (preset, frame) in zip(presets, frames) {
                #expect(frame?.rgba.contains { $0 != 0 } == true, "\(preset.id) draws something")
            }
            #expect(Set(frames.compactMap { $0?.rgba }).count == presets.count, "no two presets look the same")
        }

        @Test func aWatermarkIsDrawnByTheEngineInTheTopRightOfEveryFrame() async throws {
            try await engine.registerBundledFonts(in: Repo.fonts)
            let style = try Repo.defaultStyle()
            func frame(_ mark: String?) async throws -> CaptionFrame {
                try await engine.setScene(
                    transcript: Repo.transcript(), style: style, width: 540, height: 960,
                    captionOffsetMs: 0, watermark: mark)
                return try #require(await engine.render(at: 100))  // no caption is showing
            }
            let plain = try await frame(nil)
            #expect(!plain.rgba.contains { $0 != 0 })
            #expect(await engine.watermarkRect() == nil)
            let marked = try await frame(Entitlements.watermarkText)
            let rect = try #require(await engine.watermarkRect(), "the preview keeps the mark in place by this")
            // A tall frame: below the header of the short-video apps (a tenth), above a fifth.
            #expect(rect.x > 200 && rect.y >= 96 && rect.y + rect.height <= 192 && rect.x + rect.width <= 540)
            var corner = 0
            for (i, byte) in marked.rgba.enumerated() where i % 4 == 3 && byte != 0 {
                let (x, y) = ((i / 4) % 540, (i / 4) / 540)
                #expect(x > 200 && y >= 96 && y < 192, "only in the top right: \(x),\(y)")
                corner += 1
            }
            #expect(corner > 100)
        }

        @Test func theFontsAScriptNeedsAreNamedByTheEnginesOwnRule() async throws {
            func transcript(_ language: String, _ words: [String]) -> Transcript {
                let spoken = words.enumerated().map { Word(text: $1, start: Double($0), end: Double($0) + 1) }
                return Transcript(
                    language: language, languageDetection: .manual, duration: Double(words.count),
                    segments: [TranscriptSegment(id: "a", words: spoken, start: 0, end: Double(words.count), text: words.joined(separator: " "))])
            }
            #expect(try await engine.fallbackFamilies(for: try Repo.transcript()) == [])
            #expect(try await engine.fallbackFamilies(for: transcript("ja", ["こんにちは", "世界"])) == ["Noto Sans JP"])
            #expect(try await engine.fallbackFamilies(for: transcript("zh", ["你好", "世界"])) == ["Noto Sans SC"])
            #expect(try await engine.fallbackFamilies(for: transcript("ko", ["안녕하세요"])) == ["Noto Sans KR"])
        }

        @Test func bundledFontsRegisterOnceAndInterIsOne() async throws {
            let families = try await engine.registerBundledFonts(in: Repo.fonts)
            #expect(families.contains("Inter"))
            #expect(families.contains("Poppins"), "the default preset's font ships with the engine")
            #expect(families.contains("Montserrat"), "the Bold preset's font ships with the engine")
            #expect(families.contains("Nimbus Roman"), "the Title Card preset's font ships with the engine")
            #expect(try await engine.registerBundledFonts(in: Repo.fonts) == families)
            #expect(await engine.hasFont("Inter"))
            #expect(await engine.hasFont("No Such Family") == false)
        }

        @Test func aSceneDrawsAFrameAtAWordAndNothingInALongGap() async throws {
            try await scene()
            let frame = try #require(await engine.render(at: 0.7))
            #expect((frame.width, frame.height) == (270, 480))
            #expect(frame.rgba.count == 270 * 480 * 4)
            #expect(frame.rgba.contains { $0 != 0 })
            let again = await engine.render(at: 0.7)
            #expect(again == nil, "unchanged since the last call")
            let gap = try #require(await engine.render(at: 2.2), "the gap clears the line")
            #expect(gap.rgba.allSatisfy { $0 == 0 })
            #expect(await engine.activeCaption() == nil)
        }

        @Test func theActiveCaptionReportsItsWordsInFrame() async throws {
            try await scene()
            _ = await engine.render(at: 0.7)
            let caption = try #require(await engine.activeCaption())
            #expect(caption.index == 0)
            #expect(caption.words.count == 3, "one two three")
            #expect(caption.words.allSatisfy { $0.x >= 0 && $0.x + $0.width <= 270 })
            let first = caption.words[0]
            #expect(caption.bounds.contains(x: first.x + 1, y: first.y + 1))
        }

        @Test func theOffsetShiftsWhenALineShows() async throws {
            try await scene(offsetMs: 500)
            _ = await engine.render(at: 0.7)
            #expect(await engine.activeCaption() == nil, "line one now starts at 1.0")
            _ = await engine.render(at: 1.2)
            #expect(await engine.activeCaption() != nil)
        }

        @Test func aSceneTheEngineRejectsThrowsItsReason() async throws {
            var style = try Repo.defaultStyle()
            style.textColor = "red"
            await #expect(throws: EngineError.self) {
                try await engine.setScene(
                    transcript: Repo.transcript(), style: style, width: 270, height: 480,
                    captionOffsetMs: 0)
            }
        }

        @Test func theCaptionSnapsToTheCentreAndTheMarginsWithinThePull() async throws {
            // A 400 pt axis with 8 pt of pull (0.02 of it), margins of 0.06, a block 0.25 long held by its middle.
            func snap(_ p: Double, _ anchor: BlockAnchor = .middle) -> SnappedAxis {
                CaptionEngine.snappedAxis(position: p, extent: 0.25, anchor: anchor, size: 400, threshold: 8, margin: 0.06)
            }
            #expect(snap(0.51) == SnappedAxis(position: 0.5, line: 0.5))
            #expect(snap(0.53).line == nil && abs(snap(0.53).position - 0.53) < 1e-6)
            // Its start on the near margin (held at 0.06 + 0.125), its end on the far one (0.94 - 0.125).
            #expect(snap(0.19).line == Float(0.06).asDouble && abs(snap(0.19).position - 0.185) < 1e-6)
            #expect(snap(0.82).line == Float(0.94).asDouble && abs(snap(0.82).position - 0.815) < 1e-6)
            // A block held by its start has that edge, and not its middle, at the position.
            #expect(abs(snap(0.07, .start).position - 0.06) < 1e-6)
            #expect(abs(snap(0.38, .start).position - 0.375) < 1e-6, "its middle goes to the centre")
            #expect(abs(snap(0.93, .end).position - 0.94) < 1e-6)
        }

        @Test func linesAreCutLikeTheExportAndShowShiftedTimes() async throws {
            let t = try Repo.transcript()
            let lines = try await engine.lines(t, wordsPerLine: 3, offsetMs: 0)
            #expect(lines.map(\.text) == ["one two three.", "Four"])
            #expect(lines[0].from == 0 && lines[0].count == 3 && lines[1].from == 3)
            let shifted = try await engine.lines(t, wordsPerLine: 3, offsetMs: 500)
            #expect(abs(shifted[0].start - 1.0) < 1e-5 && abs(shifted[0].end - 2.2) < 1e-5)
        }

        @Test func retimingPushesNeighboursAlongAndWritesUnshiftedTimes() async throws {
            let t = try Repo.transcript()
            let past = try await engine.retimeWord(t, index: 2, edge: .end, time: 3.5, offsetMs: 0)
            #expect(abs(past.words[2].end - 2.95) < 1e-5, "four gives way, down to its minimum")
            #expect(abs(past.words[3].start - 2.95) < 1e-5 && past.words[3].end == t.words[3].end)
            let shown = try await engine.retimeWord(t, index: 2, edge: .end, time: 2.1, offsetMs: 500)
            #expect(abs(shown.words[2].end - 1.6) < 1e-5, "unshifted on write")
            let start = try await engine.retimeWord(t, index: 0, edge: .start, time: 0.2, offsetMs: 0)
            #expect(abs(start.words[0].start - 0.2) < 1e-5)
        }

        @Test func aWordIsRenamedDeletedOrRefused() async throws {
            let t = try Repo.transcript()
            let renamed = try await engine.setWord(t, index: 2, text: "  tres ")
            #expect(renamed.words[2].text == "tres" && renamed.words[2].start == t.words[2].start)
            #expect(renamed.words[2].confidence == t.words[2].confidence)
            let removed = try await engine.setWord(t, index: 1, text: "")
            #expect(removed.words.map(\.text) == ["one", "three.", "Four"])
            #expect(removed.segments[0].text == "one")
            let spaced = try await engine.setWord(t, index: 0, text: " uno   dos ")
            #expect(spaced.words.map(\.text) == ["uno dos", "two", "three.", "Four"], "spaces inside stay: one word")
            #expect(spaced.words[0].start == t.words[0].start && spaced.words[0].end == t.words[0].end)
            await #expect(throws: EngineError.self) {
                try await engine.setWord(t, index: 9, text: "x")
            }
        }

        @Test func aWordIsMarkedToStandOutAndUnmarkedWithNoFieldLeft() async throws {
            let t = try Repo.transcript()
            let marked = try await engine.emphasizeWord(t, index: 1, on: true)
            #expect(marked.words.map(\.emphasis) == [false, true, false, false])
            #expect(marked.words[1].text == t.words[1].text && marked.words[1].start == t.words[1].start)
            let cleared = try await engine.emphasizeWord(marked, index: 1, on: false)
            #expect(cleared.words.allSatisfy { !$0.emphasis })
            let json = String(decoding: try JSONEncoder().encode(cleared), as: UTF8.self)
            #expect(!json.contains("emphasis"), "an unmarked word is written as the API writes it")
            await #expect(throws: EngineError.self) {
                try await engine.emphasizeWord(t, index: 9, on: true)
            }
        }

        @Test func subtitlesAreTheCaptionLinesWithTheOffset() async throws {
            let t = try Repo.transcript()
            let srt = try await engine.subtitles(t, wordsPerLine: 2, offsetMs: 0, format: .srt)
            let lines = try await engine.lines(t, wordsPerLine: 2, offsetMs: 0)
            #expect(srt.hasPrefix("1\n00:00:"))
            #expect(srt.components(separatedBy: "\n\n").filter { !$0.isEmpty }.count == lines.count)
            for line in lines { #expect(srt.contains(line.text)) }
            let vtt = try await engine.subtitles(t, wordsPerLine: 2, offsetMs: 1000, format: .vtt)
            #expect(vtt.hasPrefix("WEBVTT\n\n"))
            #expect(vtt.contains("<00:00:0"), "each word is tagged with its time")
            #expect(vtt != (try await engine.subtitles(t, wordsPerLine: 2, offsetMs: 0, format: .vtt)))
        }

        @Test func aFrameBecomesAPremultipliedCoreImageImage() throws {
            // One straight-alpha pixel: (200, 100, 50) at alpha 128.
            let frame = CaptionFrame(width: 1, height: 1, rgba: Data([200, 100, 50, 128]))
            let off = NSNull()
            let context = CIContext(options: [.workingColorSpace: off, .outputColorSpace: off])
            var out = [UInt8](repeating: 0, count: 4)
            context.render(
                frame.ciImage, toBitmap: &out, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                format: .RGBA8, colorSpace: nil)
            // Premultiplied: each colour scaled by 128/255.
            #expect(out[3] == 128)
            #expect(abs(Int(out[0]) - 100) <= 2 && abs(Int(out[1]) - 50) <= 2 && abs(Int(out[2]) - 25) <= 2)
        }
    }
}

private extension Float { var asDouble: Double { Double(self) } }
