import SwiftUI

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
