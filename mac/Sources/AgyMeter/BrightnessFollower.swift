import AgyMeterBLE
import AgyMeterCore
import CoreGraphics
import Foundation

/// Sends the built-in screen's brightness to the display, for its "follows
/// Mac" setting. macOS has no public way to read screen brightness, or to
/// be told when it changes, so this reads it through the private
/// DisplayServices framework twice a second. If a macOS update takes that
/// away, nothing is sent and the display stays at its middle level.
/// External monitors don't answer, so with the lid closed the display keeps
/// the last level it was sent.
@MainActor
final class BrightnessFollower {
    private let display: DisplayLink
    private var task: Task<Void, Never>?
    private var lastSent: Double?

    /// How often the brightness is read.
    static let interval: Duration = .milliseconds(500)
    /// Smaller changes aren't sent: the display can't show them, and
    /// auto-brightness wobbles.
    static let minimumChange = 0.015

    init(display: DisplayLink) {
        self.display = display
    }

    func start() {
        guard task == nil else { return }
        task = Task { [weak self] in
            while !Task.isCancelled {
                self?.check()
                try? await Task.sleep(for: Self.interval)
            }
        }
    }

    private func check() {
        guard let level = BuiltInScreen.brightness() else { return }
        // Small changes wait, but the very bottom (the display turns off)
        // and the top are always sent.
        if let lastSent, level == lastSent
            || (abs(level - lastSent) < Self.minimumChange && level > 0 && level < 1) { return }
        lastSent = level
        display.send(DevicePayload.brightness(level), slot: "brightness")
    }
}

/// The built-in screen's brightness, 0...1, or nil when there's no built-in
/// screen online (the lid closed) or it can't be read.
enum BuiltInScreen {
    private typealias GetBrightness = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32

    private static let getBrightness: GetBrightness? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices",
                                  RTLD_NOW),
            let symbol = dlsym(handle, "DisplayServicesGetBrightness")
        else { return nil }
        return unsafeBitCast(symbol, to: GetBrightness.self)
    }()

    static func brightness() -> Double? {
        guard let getBrightness else { return nil }
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(UInt32(ids.count), &ids, &count) == .success,
            let builtIn = ids.prefix(Int(count)).first(where: { CGDisplayIsBuiltin($0) != 0 })
        else { return nil }
        var level: Float = -1
        guard getBrightness(builtIn, &level) == 0, (0...1).contains(level) else { return nil }
        return Double(level)
    }
}
