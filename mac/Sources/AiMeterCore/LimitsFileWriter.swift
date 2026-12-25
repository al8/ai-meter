import Foundation

/// Keeps `limits.json` on disk. New contents replace the file in one step,
/// so a reader never sees half of it. Unchanged contents only move the
/// file's modified time on, which tells readers AiMeter is still running.
public struct LimitsFileWriter {
    public let url: URL
    /// What this writer last put in the file; nil before the first write.
    private var written: Data?

    public init(url: URL = LimitsFile.defaultURL) {
        self.url = url
    }

    /// If this throws, the file and its modified time are as they were, and
    /// the next call tries again.
    public mutating func update(_ contents: Data, at now: Date = Date()) throws {
        if contents == written {
            do {
                try FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: url.path)
                return
            } catch {
                // Someone deleted the file, say: write it again.
            }
        }
        try replace(with: contents)
        written = contents
    }

    /// Writes a temporary file in the same folder and renames it over the
    /// old one. Its name is always the same, so a crash can leave at most
    /// one behind, and the next write reuses it.
    private func replace(with contents: Data) throws {
        let folder = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let temporary = folder.appending(path: ".\(url.lastPathComponent).tmp")
        do {
            try contents.write(to: temporary)
            guard rename(temporary.path, url.path) == 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            throw error
        }
    }
}
