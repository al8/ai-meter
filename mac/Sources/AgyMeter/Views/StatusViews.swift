import AgyMeterCore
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
