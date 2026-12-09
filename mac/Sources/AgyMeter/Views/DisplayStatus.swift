import AgyMeterBLE
import SwiftUI

/// One line about the desk display: whether it's connected, and if not, why.
struct DisplayStatus: View {
    let link: DisplayLink

    var body: some View {
        Label(text, systemImage: symbol)
            .font(.caption)
            .foregroundStyle(isProblem ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
            .fixedSize(horizontal: false, vertical: true)
    }

    private var text: String {
        switch link.state {
        case .idle: "Display: not started"
        case .bluetoothOff: "Display: Bluetooth is off"
        case .unauthorized: "Display: allow Bluetooth in System Settings › Privacy & Security › Bluetooth"
        case .unsupported: "Display: this Mac has no Bluetooth LE"
        case .searching: "Display: looking for an AgyMeter display…"
        case .connecting(let name): "Display: waiting for \(name)…"
        case .connected(let name): "Display: \(name) connected"
        }
    }

    private var symbol: String {
        switch link.state {
        case .connected: "display"
        case .bluetoothOff, .unauthorized, .unsupported: "exclamationmark.triangle"
        default: "antenna.radiowaves.left.and.right"
        }
    }

    private var isProblem: Bool {
        switch link.state {
        case .bluetoothOff, .unauthorized, .unsupported: true
        default: false
        }
    }
}
