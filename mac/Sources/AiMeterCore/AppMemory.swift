import Darwin
import Foundation

/// Memory per app, for the RAM % tooltip's "Top apps" list: each process's
/// physical footprint (what Activity Monitor's Memory column shows), added
/// up by the app responsible for it, so Chrome's helpers count toward
/// Chrome and LM Studio's model runner toward LM Studio.
///
/// Only the user's own processes can be read without root, so system
/// processes such as WindowServer aren't counted.
public struct AppMemory: Equatable, Sendable {
    public let name: String
    public let bytes: UInt64

    public init(name: String, bytes: UInt64) {
        self.name = name
        self.bytes = bytes
    }

    /// The `count` apps using the most memory, largest first. About 30 ms;
    /// call it off the main thread.
    public static func top(_ count: Int) -> [AppMemory] {
        var totals: [String: UInt64] = [:]
        var names: [String: String] = [:]  // responsible path → name
        for pid in allPIDs() {
            guard let footprint = footprint(of: pid) else { continue }
            let owner = responsiblePID(for: pid)
            guard let path = path(of: owner) ?? path(of: pid) else { continue }
            let name = names[path] ?? appName(forExecutable: path)
            names[path] = name
            totals[name, default: 0] += footprint
        }
        return ranked(totals, count: count)
    }

    /// Largest first; ties by name, so the order is stable.
    static func ranked(_ totals: [String: UInt64], count: Int) -> [AppMemory] {
        totals.map { AppMemory(name: $0.key, bytes: $0.value) }
            .sorted { $0.bytes != $1.bytes ? $0.bytes > $1.bytes : $0.name < $1.name }
            .prefix(count)
            .map { $0 }
    }

    /// The name to show for an executable: the outermost app bundle's display
    /// name ("Google Chrome" for its helpers too), else the file name
    /// ("node").
    static func appName(forExecutable path: String) -> String {
        if let range = path.range(of: ".app/") {
            let appPath = String(path[..<range.lowerBound]) + ".app"
            let info = Bundle(path: appPath)?.infoDictionary
            if let name = info?["CFBundleDisplayName"] as? String ?? info?["CFBundleName"] as? String,
               !name.isEmpty {
                return name
            }
            return ((appPath as NSString).lastPathComponent as NSString).deletingPathExtension
        }
        return (path as NSString).lastPathComponent
    }

    /// "15.3 GB", in binary gigabytes as Activity Monitor counts them;
    /// never below "0.1 GB".
    public static func gigabytes(_ bytes: UInt64) -> String {
        let gb = max(Double(bytes) / 1_073_741_824, 0.1)
        return String(format: "%.1f GB", gb)
    }

    // MARK: - Darwin

    private static func allPIDs() -> [pid_t] {
        let estimate = proc_listallpids(nil, 0)
        guard estimate > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(estimate) + 64)
        let n = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        guard n > 0 else { return [] }
        return pids.prefix(Int(n)).filter { $0 > 0 }
    }

    /// Nil for processes this user can't read (other users', the kernel's).
    private static func footprint(of pid: pid_t) -> UInt64? {
        var info = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
            }
        }
        return result == 0 ? info.ri_phys_footprint : nil
    }

    private static func path(of pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return String(decoding: buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    private typealias ResponsibleFn = @convention(c) (pid_t) -> pid_t

    /// libsystem's `responsibility_get_pid_responsible_for_pid`, which
    /// Activity Monitor uses to group helpers under their app. It isn't in
    /// the public headers, so it's looked up at run time; without it, each
    /// process counts on its own.
    private static let responsible: ResponsibleFn? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid")
        else { return nil }
        return unsafeBitCast(symbol, to: ResponsibleFn.self)
    }()

    private static func responsiblePID(for pid: pid_t) -> pid_t {
        guard let responsible else { return pid }
        let owner = responsible(pid)
        return owner > 0 ? owner : pid
    }
}
