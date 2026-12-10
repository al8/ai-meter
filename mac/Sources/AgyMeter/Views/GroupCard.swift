import AgyMeterCore
import SwiftUI

struct GroupCard: View {
    let group: QuotaGroup
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(group.shortName).font(.subheadline.weight(.semibold))
                if !group.models.isEmpty {
                    Text(group.models.joined(separator: ", "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            ForEach(orderedBuckets) { bucket in
                BucketRow(bucket: bucket.current(at: now), pace: bucket.pace(at: now), now: now)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quinary, in: RoundedRectangle(cornerRadius: 10))
    }

    /// The 5-hour limit first: it's the one that runs out within a sitting.
    private var orderedBuckets: [Bucket] {
        group.buckets.sorted { rank($0.window) < rank($1.window) }
    }

    private func rank(_ w: QuotaWindow) -> Int {
        switch w {
        case .fiveHour: 0
        case .weekly: 1
        case .other: 2
        }
    }
}

struct BucketRow: View {
    let bucket: Bucket
    let pace: Pace
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(bucket.window.label).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text("\(Format.percent(bucket.remaining)) left")
                    .font(.callout.weight(.medium))
                    .monospacedDigit()
            }
            QuotaBar(
                remaining: bucket.remaining,
                // Where the fill would sit if quota went exactly as fast as time.
                paceMark: bucket.elapsedFraction(at: now).map { 1 - $0 },
                tint: tint
            )
            .help(barHelp)
            Text(detail).font(.caption2).foregroundStyle(.secondary)
        }
    }

    /// The same colours and rules as the desk display (firmware/src/ui.cpp):
    /// 5-hour blue and Weekly green while all is well, then amber, then red.
    private var tint: Color {
        if pace == .exhausted || bucket.remaining < 0.2 { return .red }
        if pace == .ahead || bucket.remaining < 0.5 { return .orange }
        return bucket.window == .fiveHour ? .blue : .green
    }

    /// The bar's tooltip: what's left, where the pace line is, and what
    /// that means for this limit.
    private var barHelp: String {
        let left = Format.percent(bucket.remaining)
        switch pace {
        case .notStarted:
            return "\(left) left. This window hasn't started: it's full until you use it."
        case .exhausted:
            return "Used up. It refills when the window resets."
        case .unknown:
            return "\(left) left. There's no reset time, so pace can't be judged."
        case .onPace, .ahead:
            let line = bucket.elapsedFraction(at: now).map { " The line marks \(Format.percent(1 - $0)): what you'd have left by now at an even pace." } ?? ""
            let verdict = pace == .ahead
                ? "You're using it faster than time is passing: at this rate it runs out before the reset."
                : "You're on track to last until the reset."
            return "\(left) left.\(line) \(verdict)"
        }
    }

    private var detail: String {
        let reset = bucket.resetsAt.map { "resets in \(Format.duration($0.timeIntervalSince(now)))" }
        switch pace {
        case .notStarted: return "Not started: full until you use it"
        case .exhausted: return "Used up" + (reset.map { ", \($0)" } ?? "")
        case .ahead: return "Ahead of pace" + (reset.map { ", \($0)" } ?? "")
        case .onPace: return reset.map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? ""
        case .unknown: return "Reset time unknown"
        }
    }
}

struct QuotaBar: View {
    let remaining: Double
    let paceMark: Double?
    let tint: Color

    /// Every bar is this tall, with or without a pace marker.
    static let height: CGFloat = 12

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            // The fill and the marker are overlays, so neither can change the
            // bar's size: an earlier version stretched every bar that had a
            // marker to the marker's height.
            Capsule()
                .fill(.quaternary)
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(tint)
                        .frame(width: remaining > 0 ? max(width * remaining, Self.height) : 0)
                }
                .overlay(alignment: .leading) {
                    if let paceMark {
                        RoundedRectangle(cornerRadius: 1)
                            .fill(.primary.opacity(0.75))
                            .frame(width: 2)
                            .offset(x: min(max(width * paceMark - 1, 0), width - 2))
                    }
                }
        }
        .frame(height: Self.height)
        .padding(.vertical, 3)
    }
}
