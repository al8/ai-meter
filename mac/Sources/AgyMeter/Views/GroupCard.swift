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
            Text(detail).font(.caption2).foregroundStyle(.secondary)
        }
    }

    private var tint: Color {
        if pace == .exhausted || bucket.remaining < 0.2 { return .red }
        if pace == .ahead || bucket.remaining < 0.5 { return .orange }
        return .green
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

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule()
                    .fill(tint)
                    .frame(width: remaining > 0 ? max(geo.size.width * remaining, 6) : 0)
                if let paceMark {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(.primary.opacity(0.75))
                        .frame(width: 2, height: geo.size.height + 6)
                        .offset(x: min(max(geo.size.width * paceMark - 1, 0), geo.size.width - 2))
                        .help("Pace: where this bar would be if usage matched elapsed time")
                }
            }
        }
        .frame(height: 6)
        .padding(.vertical, 3)
    }
}
