import AiMeterBLE
import AppKit
import SwiftUI

@main
struct AiMeterApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    // Plain stored properties, not @State: the SwiftUI macros ship only
    // with Xcode, and this builds with the Command Line Tools. The App value
    // is made once, and @Observable drives the updates.
    private let display: DisplayLink
    private let store: UsageStore
    private let brightness: BrightnessFollower
    private let monitor: SystemMonitor
    private let system: SystemFollower
    private let limits: LimitsFollower
    private let loginItem = LoginItem()

    init() {
        // Tooltips (the bars explain themselves on hover) appear after 50 ms
        // instead of the system's second or so. AppKit reads this setting,
        // in milliseconds, for the whole app. Registered defaults aren't
        // saved, so nothing is written to the app's preferences.
        UserDefaults.standard.register(defaults: ["NSInitialToolTipDelay": 50])
        display = DisplayLink()
        store = UsageStore(display: display)
        brightness = BrightnessFollower(display: display)
        monitor = SystemMonitor()
        system = SystemFollower(display: display, monitor: monitor)
        limits = LimitsFollower(store: store, monitor: monitor)
        display.start()
        brightness.start()
        system.start()
        // A snapshot run may be beside the real app, which owns the file.
        if !CommandLine.arguments.contains("--snapshot") { limits.start() }
        monitor.start()
    }

    var body: some Scene {
        MenuBarExtra {
            UsagePanel(store: store, loginItem: loginItem, display: display, monitor: monitor)
        } label: {
            MenuBarLabel(store: store, monitor: monitor)
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // The bundle's Info.plist sets LSUIElement; this covers `swift run`,
        // so a debug run doesn't put an icon in the Dock either.
        NSApp.setActivationPolicy(.accessory)

        // `AiMeter --snapshot out.png`: render the panel with live data to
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
