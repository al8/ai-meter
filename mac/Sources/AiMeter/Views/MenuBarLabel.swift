import AiMeterCore
import AppKit
import SwiftUI

/// The menu bar item: the percent, plus a thermometer and/or memory chip
/// when the Mac's thermal or memory pressure is raised (option B in
/// `docs/mockups/menubar-label.html`).
struct MenuBarLabel: View {
    let store: UsageStore
    let monitor: SystemMonitor

    var body: some View {
        // Keep this a plain Text or Image: MenuBarExtra turns its label into
        // a status item and draws nothing for richer views (a TimelineView
        // here left no item at all). The store's `now` ticks instead, and
        // `pressure` changes only when a level does.
        let text = store.menuBarText(at: store.now)
        let pressure = monitor.pressure
        if pressure.isRaised {
            Image(nsImage: MenuBarImage.make(text: text, pressure: pressure))
        } else {
            Text(text)
        }
    }
}

/// Draws the percent and the pressure symbols into one image. A Text can't
/// do it: the menu bar draws a Text's symbols in one colour. The image is
/// not a template, so it keeps its amber and red, and it draws on demand,
/// so the text colour follows the menu bar's light or dark appearance.
@MainActor
enum MenuBarImage {
    static let gap: CGFloat = 3

    static func make(text: String, pressure: MenuBarPressure) -> NSImage {
        let font = NSFont.menuBarFont(ofSize: 0)
        let label = NSAttributedString(string: text, attributes: [.font: font])
        let textSize = label.size()

        let config = NSImage.SymbolConfiguration(pointSize: font.pointSize, weight: .regular)
        var icons: [(image: NSImage, color: NSColor)] = []
        if let name = pressure.thermalSymbol,
           let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config) {
            icons.append((image, color(SystemReading.thermalTint(pressure.thermal))))
        }
        if let name = pressure.memorySymbol,
           let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config) {
            icons.append((image, color(SystemReading.memoryPressureTint(pressure.memory))))
        }

        let width = ceil(textSize.width + icons.reduce(0) { $0 + gap + $1.image.size.width })
        let height = ceil(max(textSize.height, icons.map(\.image.size.height).max() ?? 0))
        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { _ in
            // Resolved now, in the menu bar's appearance.
            let colored = NSAttributedString(string: text, attributes: [
                .font: font, .foregroundColor: NSColor.labelColor,
            ])
            colored.draw(at: NSPoint(x: 0, y: (height - textSize.height) / 2))
            var x = textSize.width
            for icon in icons {
                x += gap
                let size = icon.image.size
                let rect = NSRect(x: x, y: (height - size.height) / 2, width: size.width, height: size.height)
                tinted(icon.image, icon.color).draw(in: rect)
                x += size.width
            }
            return true
        }
        image.isTemplate = false
        let spoken = pressure.spokenDescription
        image.accessibilityDescription = spoken.isEmpty ? text : "\(text), \(spoken)"
        return image
    }

    /// The symbol (a template) filled with `color`.
    private static func tinted(_ symbol: NSImage, _ color: NSColor) -> NSImage {
        NSImage(size: symbol.size, flipped: false) { rect in
            symbol.draw(in: rect)
            color.set()
            rect.fill(using: .sourceAtop)
            return true
        }
    }

    private static func color(_ tint: SystemReading.Tint) -> NSColor {
        switch tint {
        case .red: .systemRed
        case .amber: .systemOrange
        case .blue: .systemBlue
        case .green: .labelColor
        }
    }
}

/// The status item's tooltip. MenuBarExtra has no way to set one, so this
/// finds its button (an NSStatusBarButton in the app's status bar window)
/// and sets the tooltip there.
@MainActor
enum StatusItemTooltip {
    static func set(_ text: String) {
        for window in NSApp.windows where window.className.contains("NSStatusBarWindow") {
            if let button = window.contentView.flatMap(statusButton(in:)) { button.toolTip = text }
        }
    }

    private static func statusButton(in view: NSView) -> NSStatusBarButton? {
        if let button = view as? NSStatusBarButton { return button }
        for sub in view.subviews {
            if let button = statusButton(in: sub) { return button }
        }
        return nil
    }
}
