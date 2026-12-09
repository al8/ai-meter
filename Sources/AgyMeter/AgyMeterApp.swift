import AppKit
import SwiftUI

@main
struct AgyMeterApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    // Plain stored properties, not @State: the SwiftUI macros ship only
    // with Xcode, and this builds with the Command Line Tools. The App value
    // is made once, and @Observable drives the updates.
    private let store = UsageStore()
    private let loginItem = LoginItem()

    var body: some Scene {
        MenuBarExtra {
            UsagePanel(store: store, loginItem: loginItem)
        } label: {
            MenuBarLabel(store: store)
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // The bundle's Info.plist sets LSUIElement; this covers `swift run`,
        // so a debug run doesn't put an icon in the Dock either.
        NSApp.setActivationPolicy(.accessory)

        // `AgyMeter --snapshot out.png`: render the panel with live data to
        // an image and quit. For screenshots, and for checking the layout
        // without opening the menu.
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
            Task { @MainActor in
                await Snapshot.write(to: URL(fileURLWithPath: args[i + 1]))
                NSApp.terminate(nil)
            }
        }
    }
}

@MainActor
enum Snapshot {
    static func write(to url: URL) async {
        // A polling store would already be refreshing, and this refresh
        // would return at once with no data.
        let store = UsageStore(polling: false)
        await store.refresh()
        let view = UsagePanel(store: store, loginItem: LoginItem())
            .background(Color(nsColor: .windowBackgroundColor))
            .environment(\.colorScheme, NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .dark : .light)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.nsImage,
              let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
        else {
            FileHandle.standardError.write(Data("snapshot: render failed\n".utf8))
            return
        }
        try? png.write(to: url)
        print("snapshot: \(store.menuBarText(at: Date())) → \(url.path)")
    }
}
