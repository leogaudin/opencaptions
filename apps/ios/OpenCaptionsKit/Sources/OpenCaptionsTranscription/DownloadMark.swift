import Foundation

/// A mark beside a model's folder from the moment its download starts until it is whole. The folder and some
/// of its files are there long before the last one, so without it a download that was cut off (the app
/// closed, the network gone) looked like a model ready to use.
enum DownloadMark {
    private static func file(_ folder: URL) -> URL {
        folder.deletingLastPathComponent().appendingPathComponent(".\(folder.lastPathComponent).downloading")
    }

    static func isUnfinished(_ folder: URL) -> Bool {
        FileManager.default.fileExists(atPath: file(folder).path)
    }

    /// Runs the download of `folder`, marked until it succeeds.
    static func during<T>(_ folder: URL, _ download: () async throws -> T) async throws -> T {
        try FileManager.default.createDirectory(at: folder.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: file(folder))
        let result = try await download()
        try Task.checkCancellation()
        try FileManager.default.removeItem(at: file(folder))
        return result
    }
}
