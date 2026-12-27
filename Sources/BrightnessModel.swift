import AppKit

/// Dims external displays by scaling the picture macOS sends them, so 100% is the brightness set on
/// the monitor itself. This Dell ignores brightness commands sent over its cable. macOS restores the
/// normal picture by itself when DeskDial exits.
@MainActor
final class BrightnessModel: ObservableObject {
    @Published private(set) var isAvailable = false
    @Published private(set) var failed = false
    @Published private(set) var brightness = UserDefaults.standard.object(forKey: "brightness") as? Double ?? 1

    /// At 0% the picture keeps this much light, so the screen never goes black.
    private static let dimmest = 0.15

    private struct ColorTable {
        var red = [CGGammaValue](repeating: 0, count: 256)
        var green = [CGGammaValue](repeating: 0, count: 256)
        var blue = [CGGammaValue](repeating: 0, count: 256)
        var count: UInt32 = 0
    }

    /// Each display's table from before DeskDial changed it. Always scaled from this, so dimming
    /// never builds on itself.
    private var originals: [CGDirectDisplayID: ColorTable] = [:]

    func start() {
        apply()
        // macOS can reset the picture when displays change or wake, sometimes a moment afterwards.
        NotificationCenter.default.addObserver(
            self, selector: #selector(displaysChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(displaysChanged), name: NSWorkspace.screensDidWakeNotification, object: nil)
    }

    func setBrightness(_ value: Double) {
        brightness = min(max(value, 0), 1)
        UserDefaults.standard.set(brightness, forKey: "brightness")
        apply()
    }

    @objc private func displaysChanged() {
        apply()
        Task {
            try? await Task.sleep(for: .seconds(2))
            apply()
        }
    }

    private func apply() {
        let displays = Self.externalDisplays()
        isAvailable = !displays.isEmpty
        failed = !displays.map(dim).allSatisfy { $0 }
    }

    private func dim(_ display: CGDirectDisplayID) -> Bool {
        // Leave the display alone until it needs dimming.
        if brightness == 1, originals[display] == nil { return true }
        guard let original = originals[display] ?? Self.colorTable(of: display) else { return false }
        originals[display] = original
        let scale = CGGammaValue(Self.dimmest + (1 - Self.dimmest) * brightness)
        return CGSetDisplayTransferByTable(display, original.count, original.red.map { $0 * scale },
                                           original.green.map { $0 * scale }, original.blue.map { $0 * scale }) == .success
    }

    private static func colorTable(of display: CGDirectDisplayID) -> ColorTable? {
        var table = ColorTable()
        guard CGGetDisplayTransferByTable(display, 256, &table.red, &table.green, &table.blue, &table.count) == .success,
              table.count > 0 else { return nil }
        return table
    }

    private static func externalDisplays() -> [CGDirectDisplayID] {
        var displays = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(16, &displays, &count) == .success else { return [] }
        return displays.prefix(Int(count)).filter { CGDisplayIsBuiltin($0) == 0 }
    }
}
