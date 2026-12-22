import AiMeterBLE
import AiMeterCore
import SwiftUI

/// One line about the desk display: whether it's connected, and if not, why;
/// and what to press to pair one (docs/mockups/pairing.html).
struct DisplayStatus: View {
    let link: DisplayLink

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                line
                // Only while there's no paired display to wait for.
                if link.state == .searching {
                    Spacer(minLength: 4)
                    Button("Set up a display…") { NSWorkspace.shared.open(Self.setupPage) }
                        .controlSize(.small)
                        .fixedSize()
                        .help("Opens a web page that installs AiMeter on a new display")
                }
            }
            if case .choosing(let displays) = link.state {
                ForEach(displays) { display in
                    HStack {
                        Text(display.name)
                        Spacer()
                        Button("Connect") { link.choose(display) }.controlSize(.small)
                    }
                }
            }
            if canPairAgain {
                HStack {
                    Spacer()
                    Button("Pair again") { link.pairAgain() }.controlSize(.small)
                }
            }
        }
        // When the display comes or goes. UsagePanel does it on opening.
        .task(id: link.state) { await link.checkOldPairings() }
    }

    /// While waiting for the display too: it may have been unpaired while
    /// this Mac was away, or replaced, and then never comes back.
    private var canPairAgain: Bool {
        switch link.state {
        case .notPaired, .connecting: true
        default: false
        }
    }

    private static let setupPage = URL(string: "https://al8.github.io/ai-meter/")!

    private var line: some View {
        Label {
            // Not orange too: small orange text is hard to read on the
            // panel's translucent grey.
            HStack(spacing: 4) {
                Text(text)
                // There's more on hover.
                if !help.isEmpty { Image(systemName: "info.circle") }
            }
            .foregroundStyle(isProblem ? .primary : .secondary)
        } icon: {
            Image(systemName: symbol)
                .foregroundStyle(isProblem ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
        }
            .font(.caption)
            .fixedSize(horizontal: false, vertical: true)
            .help(help)
            .onHover { if $0 { Task { await link.checkOldPairings() } } }
    }

    /// "" shows no tooltip.
    private var help: String {
        [versionHelp, oldPairingsHelp].filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    private var versionHelp: String {
        guard case .connected = link.state else { return "" }
        return link.firmwareVersion?.description ?? ""
    }

    /// "" shows no tooltip.
    private var oldPairingsHelp: String {
        let n = link.oldPairings
        if n == 0 { return "" }
        let rest = n == 1
            ? "an old pairing of this display, marked Not Connected. It does nothing, and you can remove it."
            : "\(n) old pairings of this display, marked Not Connected. They do nothing, and you can remove them."
        return "System Settings › Bluetooth still lists \(rest)"
    }

    private var text: String {
        switch link.state {
        case .idle: "Display: not started"
        case .bluetoothOff: "Display: Bluetooth is off"
        case .unauthorized: "Display: allow Bluetooth in System Settings › Privacy & Security › Bluetooth"
        case .unsupported: "Display: this Mac has no Bluetooth LE"
        case .searching: "Display: looking for an AiMeter display…"
        case .choosing: "Display: choose the one on your desk"
        case .allTaken: "Display: the one nearby is paired to another Mac. To use it here, hold + on it for 5 seconds."
        case .pairing(let name): "Display: type the code shown on \(name)"
        case .notPaired(let name, forgotten: false): "Display: \(name) isn't paired"
        case .notPaired(let name, forgotten: true): "Display: \(name) no longer knows this Mac. Remove it in System Settings › Bluetooth, then pair again."
        case .connecting(let name): "Display: waiting for \(name)…"
        case .connected(let name): "Display: \(name) connected" + (link.firmwareVersion.map { " · \($0.short)" } ?? "")
        }
    }

    private var symbol: String {
        switch link.state {
        case .connected: "display"
        case .bluetoothOff, .unauthorized, .unsupported, .allTaken, .notPaired: "exclamationmark.triangle"
        default: "antenna.radiowaves.left.and.right"
        }
    }

    private var isProblem: Bool {
        switch link.state {
        case .bluetoothOff, .unauthorized, .unsupported, .allTaken, .notPaired: true
        default: false
        }
    }
}
