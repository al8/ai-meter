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
