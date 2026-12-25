import AiMeterCore
import SwiftUI

/// Side-by-side 5-hour and Weekly quota columns rendered inside a provider's
/// unified card.
struct GroupCard: View {
    let group: QuotaGroup
    let now: Date

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            // Shortest window first: the 5-hour limit runs out within a sitting.
            let buckets = group.shortestFirst
            ForEach(buckets) { bucket in
                BucketColumn(bucket: bucket.current(at: now), pace: bucket.pace(at: now),
                             isShortest: bucket.id == buckets.first?.id, now: now)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// Worst alert tint across all buckets in a group (red > orange > nil),
    /// used to badge Antigravity's segmented tabs even when inactive.
    static func alertTint(for group: QuotaGroup, now: Date) -> Color? {
        var worst: Color?
        for raw in group.buckets {
            let b = raw.current(at: now)
            let p = raw.pace(at: now)
            if p == .exhausted || b.remaining < 0.2 { return .red }
            if p == .ahead || b.remaining < 0.5 { worst = .orange }
        }
        return worst
    }
}

struct BucketColumn: View {
    let bucket: Bucket
    let pace: Pace
    let isShortest: Bool
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(bucket.window.label)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 2)
                Text(Format.percent(bucket.remaining))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(isAlert ? tint : .primary)
            }
            QuotaBar(
                remaining: bucket.remaining,
                // Where the fill would sit if quota went exactly as fast as time.
                // Hidden when used up: with no fill to compare, it only confuses.
                paceMark: pace == .exhausted ? nil : bucket.elapsedFraction(at: now).map { 1 - $0 },
                tint: tint
            )
            .help(barHelp)
            Text(detail)
                .font(.caption)
                .fontWeight(isAlert ? .medium : .regular)
                .foregroundStyle(isAlert ? tint : .secondary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }

    private var isAlert: Bool {
        pace == .exhausted || bucket.remaining < 0.2 || pace == .ahead || bucket.remaining < 0.5
    }

    /// The same colours and rules as the desk display (firmware/src/ui.cpp):
    /// the source's shortest limit blue and the rest green while all is well,
    /// then amber, then red.
    private var tint: Color {
        if pace == .exhausted || bucket.remaining < 0.2 { return .red }
        if pace == .ahead || bucket.remaining < 0.5 { return .orange }
        return isShortest ? .blue : .green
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

    /// Compact copy sized for the 2-column layout; full explanation lives in `barHelp`.
    private var detail: String {
        // The countdown, and within 12 hours the clock time it ends: "2h 55m · 5:15".
        let dur = bucket.resetsAt.map { resetsAt in
            let countdown = Format.duration(resetsAt.timeIntervalSince(now))
            return Format.resetClock(resetsAt, now: now).map { "\(countdown) · \($0)" } ?? countdown
        }
        switch pace {
        case .notStarted: return "Not started"
        case .exhausted: return dur.map { "Used up · \($0)" } ?? "Used up"
        case .ahead: return dur.map { "Ahead · \($0)" } ?? "Ahead of pace"
        case .onPace: return dur ?? ""
        case .unknown: return "Reset unknown"
        }
    }
}

struct QuotaBar: View {
    let remaining: Double
    let paceMark: Double?
    let tint: Color

    /// Every bar is this tall, with or without a pace marker.
    static let height: CGFloat = 8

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
                            .frame(width: 2, height: Self.height + 3)
                            .offset(x: min(max(width * paceMark - 1, 0), width - 2))
                    }
                }
        }
        .frame(height: Self.height)
        .padding(.vertical, 2)
    }
}
