import Foundation
import Testing
@testable import AiMeterCore

/// The CPU and Memory rules must match `firmware/src/system.cpp`; the
/// expected values here are what the firmware produces for the same input.
@Suite struct SystemReadingTests {
    @Test func names() {
        #expect([-1, 0, 1, 2, 3, 4, 7].map(SystemReading.thermalName)
            == ["Nominal", "Nominal", "Moderate", "Heavy", "Trapping", "Sleeping", "Sleeping"])
        #expect([-1, 0, 1, 2, 5].map(SystemReading.memoryPressureName)
            == ["Normal", "Normal", "Warning", "Critical", "Critical"])
    }

    @Test func cpuTint() {
        #expect(SystemReading.cpuTint(cpu: 49, thermal: 0) == .green)
        #expect(SystemReading.cpuTint(cpu: 50, thermal: 0) == .blue)
        #expect(SystemReading.cpuTint(cpu: 79, thermal: 0) == .blue)
        #expect(SystemReading.cpuTint(cpu: 80, thermal: 0) == .amber)
        #expect(SystemReading.cpuTint(cpu: 10, thermal: 1) == .amber)
        #expect(SystemReading.cpuTint(cpu: 10, thermal: 2) == .red)
        #expect(SystemReading.cpuTint(cpu: 100, thermal: 3) == .red)
    }

    @Test func pressureTints() {
        #expect([0, 1, 2, 3].map(SystemReading.thermalTint) == [.green, .amber, .red, .red])
        #expect([0, 1, 2, 3].map(SystemReading.memoryPressureTint) == [.green, .amber, .red, .red])
    }

    @Test func swapIOText() {
        #expect(SystemReading.swapIO(0) == "0 MB/s")
        #expect(SystemReading.swapIO(0.04) == "0 MB/s")
        #expect(SystemReading.swapIO(0.05) == "0.1 MB/s")
        #expect(SystemReading.swapIO(4.2) == "4.2 MB/s")
        #expect(SystemReading.swapIO(9.94) == "9.9 MB/s")
        #expect(SystemReading.swapIO(9.96) == "10 MB/s")
        #expect(SystemReading.swapIO(10) == "10 MB/s")
        #expect(SystemReading.swapIO(163.6) == "164 MB/s")
        #expect(SystemReading.swapIO(-3) == "0 MB/s")
        #expect(SystemReading.swapIO(.nan) == "0 MB/s")
    }

    @Test func swapIOLogScale() {
        #expect(SystemReading.swapIOPercent(0) == 0)
        #expect(SystemReading.swapIOPercent(0.1) == 2)
        #expect(SystemReading.swapIOPercent(1) == 12)
        #expect(SystemReading.swapIOPercent(10) == 43)
        #expect(SystemReading.swapIOPercent(64) == 75)
        #expect(SystemReading.swapIOPercent(256) == 100)
        #expect(SystemReading.swapIOPercent(10_000) == 100)
    }

    @Test func historyKeepsTheLastSamplesOldestFirst() {
        var history = SystemHistory(capacity: 3)
        #expect(history.cpu.isEmpty && history.swapIO.isEmpty)
        for (cpu, swap) in [(10, 0.0), (20, 1.0), (130, 10.0), (-5, 64.0), (40, 256.0)] {
            history.push(metrics(cpu: cpu, swap: swap))
        }
        #expect(history.cpu == [100, 0, 40])
        #expect(history.swapIO == [43, 75, 100])
        #expect(SystemHistory().capacity == SystemReading.historyLength)
        #expect(SystemReading.historyLength == 120)
    }

    private func metrics(cpu: Int, swap: Double) -> SystemMetrics {
        SystemMetrics(
            cpuPercent: cpu, thermalLevel: 0, memoryPressure: 0,
            swapIOMegabytesPerSec: swap, memoryUsedGB: 8, memoryTotalGB: 16,
            memoryPercent: 50, swapUsedGB: 0, compressedPercent: 0
        )
    }
}

/// The menu bar's pressure icons (option B in docs/mockups/menubar-label.html).
@Suite struct MenuBarPressureTests {
    @Test func nothingWhileNormal() {
        let p = MenuBarPressure.normal
        #expect(!p.isRaised)
        #expect(p.thermalSymbol == nil && p.memorySymbol == nil)
        #expect(p.spokenDescription == "")
    }

    @Test func thermalSymbols() {
        #expect([0, 1, 2, 3, 4].map { MenuBarPressure(thermal: $0, memory: 0).thermalSymbol }
            == [nil, "thermometer.medium", "thermometer.high", "thermometer.high", "thermometer.high"])
        #expect(MenuBarPressure(thermal: 1, memory: 0).isRaised)
    }

    @Test func memorySymbols() {
        #expect([0, 1, 2].map { MenuBarPressure(thermal: 0, memory: $0).memorySymbol }
            == [nil, "memorychip", "memorychip.fill"])
        #expect(MenuBarPressure(thermal: 0, memory: 1).isRaised)
    }

    @Test func spoken() {
        #expect(MenuBarPressure(thermal: 2, memory: 1).spokenDescription
            == "Thermal pressure Heavy, memory pressure Warning")
        #expect(MenuBarPressure(thermal: 0, memory: 2).spokenDescription == "Memory pressure Critical")
    }
}

/// The RAM % tooltip's "Top apps" list.
@Suite struct AppMemoryTests {
    @Test func ranksLargestFirstThenByName() {
        let top = AppMemory.ranked(["Code": 4, "Chrome": 7, "Firefox": 4, "Slack": 1], count: 3)
        #expect(top.map(\.name) == ["Chrome", "Code", "Firefox"])
    }

    @Test func gigabytesInBinaryUnits() {
        #expect(AppMemory.gigabytes(16_428_134_400) == "15.3 GB")
        #expect(AppMemory.gigabytes(1_073_741_824) == "1.0 GB")
        #expect(AppMemory.gigabytes(1_000) == "0.1 GB")
    }

    @Test func namesFromExecutablePaths() {
        #expect(AppMemory.appName(forExecutable: "/usr/local/bin/node") == "node")
        // An app bundle that isn't there falls back to its file name.
        #expect(AppMemory.appName(forExecutable: "/nowhere/Foo Bar.app/Contents/MacOS/Foo") == "Foo Bar")
    }

    @Test func readsThisMachine() {
        let top = AppMemory.top(5)
        #expect(!top.isEmpty && top.count <= 5)
        #expect(zip(top, top.dropFirst()).allSatisfy { $0.bytes >= $1.bytes })
    }
}

@Suite struct MemoryBreakdownTests {
    /// The Memory tooltip lists app memory, wired and compressed as the
    /// parts of RAM in use; they must add up to it.
    @Test func partsAddUpToUsed() {
        let m = SystemMetricsSampler().sample()
        #expect(m.memoryUsedGB > 0)
        #expect(abs(m.appMemoryGB + m.wiredGB + m.compressedGB - m.memoryUsedGB) < 0.01)
        #expect(m.wiredGB > 0)
    }
}
