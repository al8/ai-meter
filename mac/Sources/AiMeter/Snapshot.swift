import AppKit
import SwiftUI

/// `AiMeter --snapshot out.png`: renders the panel with live data to an
/// image. For screenshots, and for checking the layout without opening the
/// menu. The renderer can't draw AppKit controls (buttons, checkboxes), so
/// they come out as placeholders.
@MainActor
enum Snapshot {
    static func write(to url: URL) async {
        // A polling store would already be refreshing, and this refresh
        // would return at once with no data.
        let store = UsageStore(polling: false)
        // The sampler needs a moment after it's made for a real CPU %; the
        // refresh gives it that, and two samples draw a line.
        let monitor = SystemMonitor()
        await store.refresh()
        monitor.tick()
        try? await Task.sleep(for: .seconds(1))
        monitor.tick()
        let view = UsagePanel(store: store, loginItem: LoginItem(), monitor: monitor)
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
