import Foundation
import Observation

/// Several videos captioned one after the other, unattended: every one is transcribed, then every one is
/// saved (so the speech model is loaded once, and gone before the first save). One that fails says why
/// and does not stop the others.
@MainActor @Observable
public final class CaptionBatch {
    public enum State: Equatable, Sendable {
        case waiting
        case transcribing(Double)
        case transcribed
        case saving(Double)
        case done(URL)
        case failed(String)
    }

    public struct Item: Identifiable, Sendable {
        public let id = UUID()
        public let source: URL
        public fileprivate(set) var state = State.waiting
        fileprivate var project: Project?
        public var name: String { source.deletingPathExtension().lastPathComponent }
    }

    /// What a batch is made of: the app's own import and transcription, and its own save.
    public struct Steps: Sendable {
        public typealias Progress = @Sendable (Double) -> Void
        let transcribe: @MainActor @Sendable (URL, @escaping Progress) async throws -> Project
        /// Between the two halves: the speech model is let go.
        let release: @MainActor @Sendable () async -> Void
        let save: @MainActor @Sendable (Project, URL, @escaping Progress) async throws -> URL

        public init(
            transcribe: @escaping @MainActor @Sendable (URL, @escaping Progress) async throws -> Project,
            release: @escaping @MainActor @Sendable () async -> Void,
            save: @escaping @MainActor @Sendable (Project, URL, @escaping Progress) async throws -> URL
        ) {
            self.transcribe = transcribe
            self.release = release
            self.save = save
        }
    }

    public private(set) var items: [Item]
    public private(set) var isRunning = false
    @ObservationIgnored private var task: Task<Void, Never>?

    public init(files: [URL]) { items = files.map { Item(source: $0) } }

    public var isFinished: Bool {
        items.allSatisfy { item in
            switch item.state {
            case .done, .failed: true
            default: false
            }
        }
    }

    public var saved: Int { items.filter { if case .done = $0.state { true } else { false } }.count }

    /// Runs what is left, saving into `folder`. Does nothing while it runs.
    public func start(savingTo folder: URL, steps: Steps) {
        guard !isRunning else { return }
        isRunning = true
        task = Task {
            await run(folder: folder, steps: steps)
            isRunning = false
        }
    }

    /// Stops after what is being done; what is saved stays, and the rest can be started again.
    public func cancel() { task?.cancel() }

    /// For the tests: waits for a run to end.
    func finished() async { await task?.value }

    private func run(folder: URL, steps: Steps) async {
        for index in items.indices where items[index].state == .waiting {
            if Task.isCancelled { break }
            items[index].state = .transcribing(0)
            do {
                items[index].project = try await steps.transcribe(items[index].source, report(index) { .transcribing($0) })
                items[index].state = .transcribed
            } catch {
                items[index].state = isCancellation(error) ? .waiting : .failed(error.localizedDescription)
            }
        }
        await steps.release()
        for index in items.indices where items[index].state == .transcribed {
            guard let project = items[index].project else { continue }
            if Task.isCancelled { break }
            items[index].state = .saving(0)
            do {
                let file = try await steps.save(project, folder, report(index) { .saving($0) })
                items[index].state = .done(file)
            } catch {
                items[index].state = isCancellation(error) ? .transcribed : .failed(error.localizedDescription)
            }
        }
    }

    private func isCancellation(_ error: any Error) -> Bool { error is CancellationError || Task.isCancelled }

    /// Progress of the item at `index`, kept to the step it was given for: a late report from a step that
    /// has ended must not put the item back in it.
    private func report(_ index: Int, _ state: @escaping @Sendable (Double) -> State) -> Steps.Progress {
        { [weak self] fraction in
            Task { @MainActor in
                guard let self else { return }
                switch (self.items[index].state, state(fraction)) {
                case (.transcribing, .transcribing), (.saving, .saving): self.items[index].state = state(fraction)
                default: break
                }
            }
        }
    }

    /// Where a video's captioned copy goes: its own name, "holiday (captioned).mp4", with a number if there
    /// is one already. Nothing in the folder is ever replaced.
    public nonisolated static func destination(for name: String, label: String, extension ext: String, in folder: URL) -> URL {
        let safe = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        let stem = "\(safe) (\(label))"
        var url = folder.appendingPathComponent("\(stem).\(ext)")
        var number = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(stem) \(number).\(ext)")
            number += 1
        }
        return url
    }
}
