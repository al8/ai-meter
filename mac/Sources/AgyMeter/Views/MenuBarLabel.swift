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
