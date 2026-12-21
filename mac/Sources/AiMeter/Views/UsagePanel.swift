import AiMeterBLE
import AiMeterCore
import SwiftUI

struct UsagePanel: View {
    let store: UsageStore
    let loginItem: LoginItem
    /// Nil in the snapshot, which doesn't touch Bluetooth.
    var display: DisplayLink? = nil
    /// The Mac's CPU and Memory, shown as two bubbles under the cards.
    var monitor: SystemMonitor? = nil

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            VStack(alignment: .leading, spacing: 10) {
                header
                content(now: context.date)
                if let monitor { SystemBubbles(monitor: monitor) }
                if let display { DisplayStatus(link: display) }
                Divider()
                FooterView(store: store, loginItem: loginItem)
            }
            .padding(14)
            .frame(width: 340)
        }
        // Each time the panel opens. Not `.task` or `.onAppear`: SwiftUI keeps
        // the panel's views when it closes, so those run only the first time.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            Task { await store.refreshIfOlder(than: 20) }
            Task { await display?.checkOldPairings() }
        }
    }

    private var header: some View {
        HStack {
            Text("AI usage").font(.headline)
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

    private func content(now: Date) -> some View {
        ForEach(store.sources) { source in
            ProviderSection(source: source, now: now, retry: {
                Task { await store.refresh(source) }
            }, setOn: { on in
                Task { await store.setOn(on, source) }
            })
        }
    }
}

/// One unified card per provider: header + model tooltip + compact age,
/// segmented switcher when a provider has multiple groups (Antigravity),
/// and side-by-side 5-hour/Weekly bars for the active group.
struct ProviderSection: View {
    let source: ProviderState
    let now: Date
    /// Reads this provider again, for the Retry button.
    var retry: () -> Void = {}
    /// Turns a source that starts off on, or off again.
    var setOn: (Bool) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            headerRow
            switch SectionContent(report: source.report, error: source.error, isOff: source.isOff) {
            case .meters(let report, let stale):
                if let stale {
                    Banner(text: "Couldn't refresh: \(stale.summary)", systemImage: "exclamationmark.triangle.fill")
                }
                if report.groups.count > 1 {
                    groupSwitcher(groups: report.groups)
                }
                if let active = source.selectedGroup {
                    GroupCard(group: active, now: now)
                }
            case .retry(let text):
                RetryView(text: text, isRefreshing: source.isRefreshing, retry: retry)
            case .error(let error):
                ErrorView(error: error)
            case .off:
                if let optIn = source.provider.optIn {
                    TurnOnView(optIn: optIn, source: source) { setOn(true) }
                }
            case .loading:
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Reading usage…").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 44)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quinary, in: RoundedRectangle(cornerRadius: 10))
        .overlay(alignment: .topLeading) {
            if source.showingModelsInfo, let models = source.selectedGroup?.models, !models.isEmpty {
                Text(models.joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .frame(maxWidth: 280, alignment: .leading)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(.primary.opacity(0.14), lineWidth: 0.5)
                    )
                    .shadow(color: .black.opacity(0.22), radius: 6, y: 3)
                    .padding(.top, 32)
                    .padding(.leading, 10)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.12), value: source.showingModelsInfo)
    }

    private var headerRow: some View {
        HStack(alignment: .center, spacing: 6) {
            Text(source.provider.displayName)
                .font(.headline)
            if let models = source.selectedGroup?.models, !models.isEmpty {
                Image(systemName: "info.circle")
                    .font(.subheadline)
                    .foregroundStyle(source.showingModelsInfo ? .primary : .secondary)
                    .contentShape(Rectangle())
                    .onHover { hovering in
                        source.showingModelsInfo = hovering
                    }
            }
            Spacer()
            if !source.isOff, let fetched = source.report?.fetchedAt {
                Text(Format.age(now.timeIntervalSince(fetched)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            if !source.isOff, source.provider.optIn != nil {
                Button("Turn off") { setOn(false) }
                    .buttonStyle(.link)
                    .font(.caption)
            }
        }
    }

    private func groupSwitcher(groups: [QuotaGroup]) -> some View {
        let activeID = source.selectedGroup?.id
        return HStack(spacing: 2) {
            ForEach(groups) { group in
                let isSelected = group.id == activeID
                let alert = GroupCard.alertTint(for: group, now: now)
                let fiveHour = group.fiveHour?.current(at: now)
                Button {
                    source.selectedGroupID = group.id
                } label: {
                    HStack(spacing: 5) {
                        if let alert {
                            Circle()
                                .fill(alert)
                                .frame(width: 7, height: 7)
                        }
                        Text(group.shortName)
                            .lineLimit(1)
                        if let fiveHour {
                            Text(Format.percent(fiveHour.remaining))
                                .monospacedDigit()
                                .foregroundStyle(alert ?? (isSelected ? .primary : .secondary))
                        }
                    }
                    .font(.subheadline.weight(isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
                    .padding(.horizontal, 6)
                    .background(
                        isSelected ? AnyShapeStyle(.background) : AnyShapeStyle(.clear),
                        in: RoundedRectangle(cornerRadius: 6)
                    )
                    .shadow(color: isSelected ? .black.opacity(0.12) : .clear, radius: 1, y: 0.5)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
    }
}
