import AiMeterCore
import SwiftUI

/// A one-line warning over readings kept from an earlier refresh.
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

/// Shown in place of the meters when there has never been a reading.
struct ErrorView: View {
    let error: UsageError

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(error.summary, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
            if let hint = error.hint {
                Text(hint).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Shown in place of the meters when a tool the provider needs is missing:
/// what to do, and a button to look again once it's done.
struct RetryView: View {
    let text: String
    let isRefreshing: Bool
    let retry: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Text(text)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button("Retry", action: retry)
                .controlSize(.small)
                .disabled(isRefreshing)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Shown in place of the meters for a source that's off: a button to turn it
/// on, and first what to know about it (docs/mockups/first-run.html).
struct TurnOnView: View {
    let optIn: OptIn
    let source: ProviderState
    let turnOn: () -> Void

    var body: some View {
        if source.confirmingTurnOn {
            VStack(alignment: .leading, spacing: 6) {
                // Only the icon is orange: small orange text is hard to read
                // on the panel's translucent grey.
                Label {
                    Text("Before you turn this on").fontWeight(.semibold)
                } icon: {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                }
                ForEach(optIn.warnings, id: \.self) { warning in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("•")
                        Text(warning).fixedSize(horizontal: false, vertical: true)
                    }
                }
                HStack {
                    Link("Read \(source.provider.displayName)'s terms", destination: optIn.terms)
                    Spacer()
                    Button("Cancel") { source.confirmingTurnOn = false }
                    Button("Turn on", action: turnOn).buttonStyle(.borderedProminent)
                }
                .controlSize(.small)
                .padding(.top, 2)
            }
            .font(.caption)
        } else {
            HStack {
                Text("Usage is off.").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Turn on…") { source.confirmingTurnOn = true }.controlSize(.small)
            }
        }
    }
}
