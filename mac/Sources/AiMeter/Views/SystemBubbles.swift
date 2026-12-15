import AiMeterCore
import SwiftUI

/// The Mac's CPU and Memory, as two bubbles under the provider cards,
/// matching the display's Summary screen (docs/ui-design.md). Each value,
/// word and sparkline explains itself on hover.
struct SystemBubbles: View {
    let monitor: SystemMonitor

    var body: some View {
        HStack(spacing: 8) {
            CpuBubble(metrics: monitor.latest, history: monitor.history.cpu)
            MemoryBubble(metrics: monitor.latest, history: monitor.history.swapIO, topApps: monitor.topApps)
        }
        // The RAM % tooltip's app list is read only while the panel is open.
        .onAppear { monitor.watchTopApps(true) }
        .onDisappear { monitor.watchTopApps(false) }
    }
}

private struct CpuBubble: View {
    let metrics: SystemMetrics?
    let history: [Int]

    var body: some View {
        let thermal = metrics?.thermalLevel ?? 0
        let thermalTint = SystemReading.thermalTint(thermal).color
        let lineTint = metrics.map { SystemReading.cpuTint(cpu: $0.cpuPercent, thermal: $0.thermalLevel).color } ?? .secondary
        Bubble(alert: metrics != nil && thermal >= 1 ? thermalTint : nil,
               sparkline: history, sparkTint: lineTint, sparkHelp: SystemTips.cpuSparkline) {
            HStack {
                BubbleTitle(text: "CPU").help(SystemTips.cpu)
                Spacer(minLength: 4)
                if let metrics {
                    Text(SystemReading.thermalName(thermal))
                        .font(.caption2.weight(.semibold))
                        // Tinted only when raised: green on the grey capsule
                        // was hard to read, and Memory's word is untinted at
                        // Normal too.
                        .foregroundStyle(thermal >= 1 ? AnyShapeStyle(thermalTint) : AnyShapeStyle(.primary))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 1)
                        .background(thermal >= 1 ? AnyShapeStyle(thermalTint.opacity(0.2)) : AnyShapeStyle(.quaternary),
                                    in: Capsule())
                        .help(SystemTips.thermal(metrics))
                }
            }
            Text(metrics.map { "\($0.cpuPercent)%" } ?? "–")
                .font(.system(size: 22, weight: .bold))
                .monospacedDigit()
                .help(metrics.map(SystemTips.cpuPercent) ?? SystemTips.waiting)
            Text(" ").font(.caption2)
        }
    }
}

private struct MemoryBubble: View {
    let metrics: SystemMetrics?
    let history: [Int]
    let topApps: [AppMemory]

    var body: some View {
        let pressure = metrics?.memoryPressure ?? 0
        let tint = SystemReading.memoryPressureTint(pressure).color
        Bubble(alert: metrics != nil && pressure >= 1 ? tint : nil,
               sparkline: history, sparkTint: metrics == nil ? .secondary : tint, sparkHelp: SystemTips.swapSparkline) {
            HStack {
                BubbleTitle(text: "MEMORY").help(metrics.map { SystemTips.memory($0, topApps: topApps) } ?? SystemTips.waiting)
                Spacer(minLength: 4)
                if let metrics {
                    Text("\(metrics.memoryPercent)%")
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .help(SystemTips.memory(metrics, topApps: topApps))
                }
            }
            Text(metrics.map { SystemReading.memoryPressureName($0.memoryPressure) } ?? "–")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(pressure >= 1 ? AnyShapeStyle(tint) : AnyShapeStyle(.primary))
                .help(metrics.map { SystemTips.memory($0, topApps: topApps) } ?? SystemTips.waiting)
            HStack {
                if let metrics {
                    Text(SystemReading.swapIO(metrics.swapIOMegabytesPerSec))
                        .foregroundStyle(metrics.swapIOMegabytesPerSec >= 1 ? .primary : .secondary)
                        .help(SystemTips.swapIO(metrics))
                    Spacer(minLength: 4)
                    if pressure >= 1 {
                        Text("Swap \(String(format: "%.1f", metrics.swapUsedGB))G")
                            .foregroundStyle(.secondary)
                            .help(SystemTips.swapUsed(metrics))
                    }
                } else {
                    Text(" ")
                }
            }
            .font(.caption2.weight(.medium))
            .monospacedDigit()
        }
    }
}

/// A rounded card with the content on top and a 2-minute sparkline in its
/// own band along the bottom, so the line never runs through the numbers.
private struct Bubble<Content: View>: View {
    let alert: Color?
    let sparkline: [Int]
    let sparkTint: Color
    let sparkHelp: String
    @ViewBuilder let content: Content

    private static var sparkHeight: CGFloat { 22 }
    /// Both bubbles are the same height, whatever their content.
    private static var height: CGFloat { 90 }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            content
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(.horizontal, 10)
        .padding(.top, 8)
        .padding(.bottom, Self.sparkHeight + 2)
        .frame(height: Self.height, alignment: .top)
        .background(alignment: .bottom) {
            Sparkline(values: sparkline, tint: sparkTint)
                .frame(height: Self.sparkHeight)
                .contentShape(Rectangle())
                .help(sparkHelp)
        }
        .background(.quinary)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(alert?.opacity(0.6) ?? .clear, lineWidth: 1)
        )
    }
}

private struct BubbleTitle: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .tracking(0.3)
            .foregroundStyle(.secondary)
    }
}

/// Values 0…100, oldest first, drawn right-aligned across the last 2
/// minutes: a short history fills only the right-hand part.
private struct Sparkline: View {
    let values: [Int]
    let tint: Color

    var body: some View {
        GeometryReader { geo in
            if let line = path(in: geo.size) {
                ZStack {
                    area(under: line, in: geo.size)
                        .fill(LinearGradient(colors: [tint.opacity(0.32), tint.opacity(0.02)],
                                             startPoint: .top, endPoint: .bottom))
                    line.stroke(tint.opacity(0.8), lineWidth: 1.2)
                }
            }
        }
    }

    private func area(under line: Path, in size: CGSize) -> Path {
        var area = line
        area.addLine(to: CGPoint(x: size.width, y: size.height))
        area.addLine(to: CGPoint(x: x(for: 0, width: size.width), y: size.height))
        area.closeSubpath()
        return area
    }

    private func x(for index: Int, width: CGFloat) -> CGFloat {
        let slots = CGFloat(SystemReading.historyLength - 1)
        let offset = CGFloat(SystemReading.historyLength - values.count)
        return (offset + CGFloat(index)) / slots * width
    }

    private func path(in size: CGSize) -> Path? {
        guard values.count >= 2 else { return nil }
        let pad: CGFloat = 2
        var p = Path()
        for (i, v) in values.enumerated() {
            let point = CGPoint(
                x: x(for: i, width: size.width),
                y: size.height - pad - CGFloat(min(max(v, 0), 100)) / 100 * (size.height - pad * 2)
            )
            if i == 0 { p.move(to: point) } else { p.addLine(to: point) }
        }
        return p
    }
}

extension SystemReading.Tint {
    var color: Color {
        switch self {
        case .green: .green
        case .blue: .blue
        case .amber: .orange
        case .red: .red
        }
    }
}

/// Hover text for each value: what it is, then what the reading means now.
enum SystemTips {
    static let waiting = "Waiting for the first reading."

    static let cpu = "Processor load across all cores, sampled once a second. The graph's colour follows load and thermal pressure."

    static func cpuPercent(_ m: SystemMetrics) -> String {
        let now = m.cpuPercent >= 80 ? "heavily loaded" : (m.cpuPercent >= 50 ? "moderately busy" : "light load")
        return "Share of all cores busy, averaged over the last second.\n\nNow \(m.cpuPercent)%: \(now)."
    }

    static func thermal(_ m: SystemMetrics) -> String {
        let now: String
        switch m.thermalLevel {
        case ...0: now = "Nominal: no heat limits, the CPU runs at full speed."
        case 1: now = "Moderate: the Mac is warm and macOS may start limiting CPU speed."
        case 2: now = "Heavy: the Mac is hot and macOS is slowing the CPU to cool it."
        case 3: now = "Trapping: very hot; macOS is throttling hard."
        default: now = "Sleeping: the Mac is too hot and is about to sleep to cool down."
        }
        return "Thermal pressure\nHow hard macOS is managing heat. Anything above Nominal can slow the CPU.\n\n\(now)"
    }

    static let cpuSparkline = "CPU, last 2 minutes\nOne sample a second; oldest on the left, now on the right. Full height is 100%."

    /// One tooltip for the MEMORY title, the RAM % and the pressure word:
    /// the numbers, the pressure in a few words, and the top user apps
    /// (docs/mockups/menubar-popover.html).
    static func memory(_ m: SystemMetrics, topApps: [AppMemory]) -> String {
        let gb = { (v: Double) in String(format: "%.1f GB", v) }
        let total = m.memoryTotalGB
        let free = max(total - m.memoryUsedGB, 0)
        let freePercent = total > 0 ? Int((free / total * 100).rounded()) : 0
        var lines = [
            "RAM in use: \(m.memoryPercent)%, \(String(format: "%.1f", m.memoryUsedGB)) of \(String(format: "%.0f", total)) GB",
            "App memory: \(gb(m.appMemoryGB))",
            "Wired (OS): \(gb(m.wiredGB))",
            "Compressed: \(gb(m.compressedGB)) (\(m.compressedPercent)%)",
            "Free: \(gb(free)) (\(freePercent)%)",
            "",
            "Pressure: \(SystemReading.memoryPressureName(m.memoryPressure))",
        ]
        switch m.memoryPressure {
        case ...0: lines.append("Plenty of memory.")
        case 1: lines.append("Compressing and swapping (\(gb(m.swapUsedGB))); apps may slow.")
        default: lines.append("Leaning on swap (\(gb(m.swapUsedGB))); quit something big.")
        }
        if !topApps.isEmpty {
            lines += ["", "Top user apps:"] + topApps.map { "\($0.name) — \(AppMemory.gigabytes($0.bytes))" }
        }
        return lines.joined(separator: "\n")
    }

    static func swapIO(_ m: SystemMetrics) -> String {
        let text = SystemReading.swapIO(m.swapIOMegabytesPerSec)
        let now: String
        if text == "0 MB/s" {
            now = "Now 0 MB/s: everything fits in RAM."
        } else if m.swapIOMegabytesPerSec < 10 {
            now = "Now \(text): light paging; usually unnoticeable."
        } else {
            now = "Now \(text): heavy paging; expect the Mac to feel sluggish."
        }
        return "Swap I/O\nMemory paged between RAM and the SSD each second (swap in + out).\n\n\(now)"
    }

    static func swapUsed(_ m: SystemMetrics) -> String {
        "Swap used\nMemory parked on the SSD because it didn't fit in RAM. Shown only on Warning or Critical.\n\n\(String(format: "%.1f", m.swapUsedGB)) GB swapped out right now."
    }

    static let swapSparkline = "Swap I/O, last 2 minutes\nOne sample a second; oldest on the left. Log scale, so small bursts still show; full height is about 256 MB/s. Flat means no swapping."
}
