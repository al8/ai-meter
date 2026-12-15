import SwiftUI

struct FooterView: View {
    let store: UsageStore
    let loginItem: LoginItem

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                // Login items need a bundled app; `swift run` has no bundle id.
                if LoginItem.isAvailable {
                    Toggle("Start at login", isOn: Binding(
                        get: { loginItem.isEnabled },
                        set: { loginItem.setEnabled($0) }
                    ))
                    .toggleStyle(.checkbox)
                    .font(.subheadline)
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
