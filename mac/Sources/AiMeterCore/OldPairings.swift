import Foundation

/// Pairings with a display that macOS still lists after it was paired again.
/// Each time, the display takes a new Bluetooth address (docs/protocol.md),
/// and macOS keeps the entry for the old one until the user removes it.
public enum OldPairings {
    /// How many there are of the display called `name`. Only right while it's
    /// connected: otherwise the pairing in use counts too. 0 if macOS can't
    /// say.
    public static func count(of name: String) async -> Int {
        let outcome = await ProcessRunner.run(
            URL(fileURLWithPath: "/usr/sbin/system_profiler"),
            arguments: ["SPBluetoothDataType", "-json"], timeout: 10)
        guard case .exited(status: 0, let stdout, _) = outcome else { return 0 }
        return count(of: name, inProfile: stdout)
    }

    /// The same, from what `system_profiler SPBluetoothDataType -json` prints:
    /// each device is an object with its name as the only key.
    static func count(of name: String, inProfile json: Data) -> Int {
        guard let root = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              let sections = root["SPBluetoothDataType"] as? [[String: Any]] else { return 0 }
        return sections
            .flatMap { $0["device_not_connected"] as? [[String: Any]] ?? [] }
            .filter { $0[name] != nil }
            .count
    }
}
