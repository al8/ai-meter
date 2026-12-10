import AgyMeterBLE
import AgyMeterCore
import SwiftUI

struct UsagePanel: View {
    let store: UsageStore
    let loginItem: LoginItem
    /// Nil in the snapshot, which doesn't touch Bluetooth.
    var display: DisplayLink? = nil

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            VStack(alignment: .leading, spacing: 12) {
                header
                content(now: context.date)
                if let display { DisplayStatus(link: display) }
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
            ProviderSection(source: source, now: now)
        }
    }
}

/// One provider: its name, when it was read, and its groups.
struct ProviderSection: View {
    let source: ProviderState
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(source.provider.displayName).font(.subheadline.weight(.semibold))
                Spacer()
                if let fetched = source.report?.fetchedAt {
                    (Text("Updated ") + Text(fetched, style: .relative) + Text(" ago"))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if let report = source.report {
                if let error = source.error {
                    Banner(text: "Couldn't refresh: \(error.summary)", systemImage: "exclamationmark.triangle.fill")
                }
                ForEach(report.groups) { group in
                    GroupCard(group: group, now: now)
                }
            } else if let error = source.error {
                ErrorView(error: error)
            } else {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Reading usage…").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 60)
            }
        }
    }
}
