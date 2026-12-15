import Darwin
import Foundation
import notify

/// Samples macOS CPU utilization, thermal pressure, memory pressure, RAM/swap
/// usage, compressed memory %, and active swap I/O rate using native Mach and
/// Darwin APIs (no subprocesses, no sudo).
public final class SystemMetricsSampler {
    private struct CpuTicks {
        var active: UInt64
        var total: UInt64
    }

    private struct SwapSample {
        var pages: UInt64
        var timestamp: ContinuousClock.Instant
    }

    private var previousCpu: CpuTicks?
    private var previousSwap: SwapSample?
    private var thermalToken: Int32 = 0
    private var hasThermalToken = false

    public init() {
        var token: Int32 = 0
        if notify_register_check("com.apple.system.thermalpressurelevel", &token) == NOTIFY_STATUS_OK {
            thermalToken = token
            hasThermalToken = true
        }
        // Prime delta-based counters so the first real sample has a baseline.
        _ = sampleCpuPercent()
        _ = readVmStats()
    }

    deinit {
        if hasThermalToken {
            notify_cancel(thermalToken)
        }
    }

    /// Reads the current system metrics snapshot.
    public func sample() -> SystemMetrics {
        let cpu = sampleCpuPercent()
        let thermal = readThermalLevel()
        let memPressure = readMemoryPressure()
        let totalBytes = ProcessInfo.processInfo.physicalMemory
        let totalGB = Double(totalBytes) / Self.bytesPerGiB
        let swapUsedGB = Double(readSwapUsedBytes()) / Self.bytesPerGiB

        var usedGB = 0.0
        var memPercent = 0
        var compressedPercent = 0
        var appGB = 0.0, wiredGB = 0.0, compressedGB = 0.0
        var swapIOMbps = 0.0

        if let vm = readVmStats() {
            let pageSize = UInt64(max(1, sysconf(_SC_PAGESIZE)))
            let internalPages = UInt64(vm.internal_page_count)
            let purgeable = min(internalPages, UInt64(vm.purgeable_count))
            let appPages = internalPages - purgeable
            let usedPages = appPages + UInt64(vm.wire_count) + UInt64(vm.compressor_page_count)
            let usedBytes = usedPages * pageSize
            usedGB = Double(usedBytes) / Self.bytesPerGiB
            appGB = Double(appPages * pageSize) / Self.bytesPerGiB
            wiredGB = Double(UInt64(vm.wire_count) * pageSize) / Self.bytesPerGiB
            compressedGB = Double(UInt64(vm.compressor_page_count) * pageSize) / Self.bytesPerGiB

            if totalBytes > 0 {
                memPercent = Int((Double(usedBytes) / Double(totalBytes) * 100).rounded())
                let compBytes = UInt64(vm.compressor_page_count) * pageSize
                compressedPercent = Int((Double(compBytes) / Double(totalBytes) * 100).rounded())
            }

            let now = ContinuousClock.now
            let swapPages = UInt64(vm.swapins) + UInt64(vm.swapouts)
            if let prev = previousSwap, swapPages >= prev.pages {
                let elapsed = prev.timestamp.duration(to: now)
                let seconds = Double(elapsed.components.seconds)
                    + Double(elapsed.components.attoseconds) / 1e18
                if seconds > 0.05 {
                    let deltaBytes = Double(swapPages - prev.pages) * Double(pageSize)
                    swapIOMbps = (deltaBytes / Self.bytesPerMiB) / seconds
                }
            }
            previousSwap = SwapSample(pages: swapPages, timestamp: now)
        }

        return SystemMetrics(
            cpuPercent: cpu,
            thermalLevel: thermal,
            memoryPressure: memPressure,
            swapIOMegabytesPerSec: swapIOMbps,
            memoryUsedGB: usedGB,
            memoryTotalGB: totalGB,
            memoryPercent: memPercent,
            swapUsedGB: swapUsedGB,
            compressedPercent: compressedPercent,
            appMemoryGB: appGB,
            wiredGB: wiredGB,
            compressedGB: compressedGB
        )
    }

    private static let bytesPerMiB = 1024.0 * 1024.0
    private static let bytesPerGiB = 1024.0 * 1024.0 * 1024.0

    private func sampleCpuPercent() -> Int {
        var cpuCount: natural_t = 0
        var infoPtr: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0

        let kr = host_processor_info(
            mach_host_self(),
            PROCESSOR_CPU_LOAD_INFO,
            &cpuCount,
            &infoPtr,
            &infoCount
        )
        guard kr == KERN_SUCCESS, let info = infoPtr else { return 0 }
        defer {
            let size = vm_size_t(infoCount) * vm_size_t(MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), size)
        }

        var active: UInt64 = 0
        var total: UInt64 = 0
        let stride = Int(CPU_STATE_MAX)
        for core in 0..<Int(cpuCount) {
            let base = core * stride
            let user = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_USER)]))
            let system = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)]))
            let nice = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)]))
            let idle = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)]))
            active &+= user &+ system &+ nice
            total &+= user &+ system &+ nice &+ idle
        }

        let current = CpuTicks(active: active, total: total)
        defer { previousCpu = current }
        guard let prev = previousCpu, current.total > prev.total, current.active >= prev.active else {
            return 0
        }
        let pct = Double(current.active - prev.active) / Double(current.total - prev.total) * 100
        return Int(pct.rounded())
    }

    private func readThermalLevel() -> Int {
        guard hasThermalToken else { return 0 }
        var state: UInt64 = 0
        guard notify_get_state(thermalToken, &state) == NOTIFY_STATUS_OK else { return 0 }
        return min(Int(state), 4)
    }

    private func readMemoryPressure() -> Int {
        // kern.memorystatus_vm_pressure_level: 1 normal, 2 warning, 4 critical.
        var level: Int32 = 1
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else {
            return 0
        }
        switch level {
        case 2: return 1
        case 4: return 2
        default: return 0
        }
    }

    private func readSwapUsedBytes() -> UInt64 {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 else { return 0 }
        return usage.xsu_used
    }

    private func readVmStats() -> vm_statistics64? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size
        )
        let kr = withUnsafeMutablePointer(to: &stats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, intPtr, &count)
            }
        }
        return kr == KERN_SUCCESS ? stats : nil
    }
}
