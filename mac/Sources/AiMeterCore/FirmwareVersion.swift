import Foundation

/// The display's firmware version, as it reports it (firmware/tools/version.py):
/// "0.2.0" for a release, "0.2.0+3 (a1b2c3d)" for one built 3 changes after
/// it, "dev (a1b2c3d)" before any release (docs/mockups/version.html).
public struct FirmwareVersion: Sendable, Equatable {
    public let full: String

    public init?(_ data: Data?) {
        guard let data, let text = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters)),
            !text.isEmpty, text.count <= 64 else { return nil }
        full = text
    }

    /// For the panel's display line: without the commit, "0.2.0+3".
    public var short: String {
        full.range(of: " (").map { String(full[..<$0.lowerBound]) } ?? full
    }

    /// For the line's tooltip.
    public var description: String {
        let parts = short.split(separator: "+", maxSplits: 1)
        guard parts.count == 2, let ahead = Int(parts[1]), short != full else { return "Firmware \(full)" }
        return "Firmware \(full): \(ahead) change\(ahead == 1 ? "" : "s") after \(parts[0])"
    }
}
