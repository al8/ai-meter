import AgyMeterCore
import ServiceManagement
import SwiftUI

struct MenuBarLabel: View {
    let store: UsageStore

    var body: some View {
        // Keep this a plain Text: MenuBarExtra turns its label into a status
        // item and draws nothing for richer views (a TimelineView here left
        // no item at all). The store's `now` ticks instead.
        Text(store.menuBarText(at: store.now))
    }
}

struct UsagePanel: View {
    let store: UsageStore
    let loginItem: LoginItem

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            VStack(alignment: .leading, spacing: 12) {
                header
                content(now: context.date)
                Divider()
                FooterView(store: store, loginItem: loginItem)
            }
            .padding(14)
            .frame(width: 320)
        }
        .task { await store.refreshIfOlder(than: 20) }
    }

    private var header: some View {
        HStack {
            Text("Antigravity usage").font(.headline)
            Spacer()
            if store.isRefreshing {
                ProgressView().controlSize(.small)
            } else {
                Button {
                    Task { await store.refresh() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .help("Refresh now")
            }
        }
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        if let report = store.report {
            if let error = store.error {
                Banner(text: "Couldn't refresh: \(error.summary)", systemImage: "exclamationmark.triangle.fill")
            }
            ForEach(report.groups) { group in
                GroupCard(group: group, now: now)
            }
        } else if let error = store.error {
            ErrorView(error: error)
        } else {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Reading quota from agy…").foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 80)
        }
    }
}

// MARK: Group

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

// MARK: Status

struct Banner: View {
    let text: String
    let systemImage: String

    var body: some View {
        Label(text, systemImage: systemImage)
            .font(.caption)
            .foregroundStyle(.orange)
            .lineLimit(3)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct ErrorView: View {
    let error: AgyError

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(error.summary, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
            Text(hint).font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var hint: String {
        switch error {
        case .notInstalled:
            "AgyMeter reads quota with the Antigravity CLI. Install Antigravity so that ~/.gemini/bin/agy exists, or set AGY_PATH."
        case .unsuccessful:
            "Check that you're signed in: run `agy usage` in a terminal."
        default:
            "Run `agy usage` in a terminal to see what it says."
        }
    }
}

struct FooterView: View {
    let store: UsageStore
    let loginItem: LoginItem

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let fetched = store.report?.fetchedAt {
                (Text("Updated ") + Text(fetched, style: .relative) + Text(" ago"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                // Login items need a bundled app; `swift run` has no bundle id.
                if LoginItem.isAvailable {
                    Toggle("Start at login", isOn: Binding(
                        get: { loginItem.isEnabled },
                        set: { loginItem.setEnabled($0) }
                    ))
                    .toggleStyle(.checkbox)
                    .font(.caption)
                }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
                    .keyboardShortcut("q")
            }
            if let error = loginItem.error {
                Text(error).font(.caption2).foregroundStyle(.red)
            }
        }
    }
}

/// Start at login, through the system's login items.
@MainActor @Observable
final class LoginItem {
    /// Login items need a bundled app; `swift run` has no bundle id.
    static var isAvailable: Bool { Bundle.main.bundleIdentifier != nil }

    private(set) var isEnabled = SMAppService.mainApp.status == .enabled
    private(set) var error: String?

    func setEnabled(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            error = nil
        } catch {
            self.error = "Couldn't change login item: \(error.localizedDescription)"
        }
        isEnabled = SMAppService.mainApp.status == .enabled
    }
}
