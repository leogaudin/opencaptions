import Foundation
import Testing
@testable import OpenCaptionsKit

@MainActor struct CaptionBatchTests {
    private struct Broken: LocalizedError { var errorDescription: String? { "No speech" } }
    private final class Log { var lines: [String] = [] }

    private func files(_ names: String...) -> [URL] { names.map { URL(fileURLWithPath: "/videos/\($0).mov") } }

    private func steps(_ log: Log, failing: String? = nil, onTranscribe: @escaping @MainActor (String) -> Void = { _ in }) throws
        -> CaptionBatch.Steps
    {
        let style = try Repo.defaultStyle()
        return .init(
            transcribe: { url, progress in
                let name = url.deletingPathExtension().lastPathComponent
                log.lines.append("transcribe \(name)")
                progress(0.5)
                onTranscribe(name)
                if name == failing { throw Broken() }
                try Task.checkCancellation()
                return Project(title: name, styleConfig: style)
            },
            release: { log.lines.append("release") },
            save: { project, folder, _ in
                log.lines.append("save \(project.title)")
                return folder.appendingPathComponent("\(project.title).mp4")
            })
    }

    @Test func everyVideoIsTranscribedThenEveryOneSavedAndAFailureStopsNoOther() async throws {
        let log = Log()
        let batch = CaptionBatch(files: files("a", "b", "c"))
        let folder = URL(fileURLWithPath: "/out")
        batch.start(savingTo: folder, steps: try steps(log, failing: "b"))
        #expect(batch.isRunning && !batch.isFinished)
        await batch.finished()
        #expect(log.lines == ["transcribe a", "transcribe b", "transcribe c", "release", "save a", "save c"])
        #expect(batch.items.map(\.state) == [
            .done(folder.appendingPathComponent("a.mp4")), .failed("No speech"), .done(folder.appendingPathComponent("c.mp4")),
        ])
        #expect(batch.saved == 2 && batch.isFinished && !batch.isRunning)
    }

    @Test func aCancelledBatchKeepsWhatIsLeftToStartAgain() async throws {
        let log = Log()
        let batch = CaptionBatch(files: files("a", "b"))
        let folder = URL(fileURLWithPath: "/out")
        batch.start(savingTo: folder, steps: try steps(log, onTranscribe: { if $0 == "b" { batch.cancel() } }))
        await batch.finished()
        #expect(batch.items.map(\.state) == [.transcribed, .waiting])
        batch.start(savingTo: folder, steps: try steps(log))
        await batch.finished()
        #expect(batch.saved == 2)
        #expect(log.lines.filter { $0 == "transcribe a" }.count == 1, "what was transcribed is not done again")
    }

    @Test func aSavedVideoNeverReplacesAFile() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        func next() -> URL { CaptionBatch.destination(for: "my: clip", label: "captioned", extension: "mp4", in: folder) }
        #expect(next().lastPathComponent == "my- clip (captioned).mp4")
        try Data().write(to: next())
        #expect(next().lastPathComponent == "my- clip (captioned) 2.mp4")
    }
}
