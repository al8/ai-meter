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
