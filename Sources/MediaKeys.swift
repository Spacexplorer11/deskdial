import AppKit

/// Handles the keyboard's volume keys while DeskDial controls the output, and its brightness keys
/// while the pointer is on an external display. Everything else passes through untouched. Needs
/// Accessibility.
@MainActor
final class MediaKeys: ObservableObject {
    @Published private(set) var isRunning = false

    private let volume: VolumeModel
    private let brightness: BrightnessModel
    private let hud = LevelHUD()
    private var tap: CFMachPort?
    private var retryTimer: Timer?

    init(volume: VolumeModel, brightness: BrightnessModel) {
        self.volume = volume
        self.brightness = brightness
    }

    func start() {
        guard tap == nil else { return }
        let systemDefined = CGEventMask(1 << NSEvent.EventType.systemDefined.rawValue)
        guard AXIsProcessTrusted(), let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: systemDefined,
            callback: { _, type, event, context in
                let keys = Unmanaged<MediaKeys>.fromOpaque(context!).takeUnretainedValue()
                // The tap is on the main run loop.
                let consumed = MainActor.assumeIsolated { keys.handle(type, event) }
                return consumed ? nil : Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            waitForPermission()
            return
        }
        retryTimer?.invalidate()
        retryTimer = nil
        self.tap = tap
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        isRunning = true
    }

    func askForPermission() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    private func waitForPermission() {
        guard retryTimer == nil else { return }
        retryTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.start() }
        }
    }

    /// Returns true when the key was ours and macOS should not see it.
    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        // Subtype 8 is the media keys. data1 holds the key, whether it went down, and repeat.
        guard let key = NSEvent(cgEvent: event),
              key.type == .systemDefined, key.subtype.rawValue == 8 else { return false }
        let code = (key.data1 >> 16) & 0xFF
        let isDown = (key.data1 >> 8) & 0xFF == 0x0A
        let isRepeat = key.data1 & 1 != 0
        switch code {
        case 0, 1, 7: guard volume.status == .active else { return false }
        case 2, 3: guard pointerIsOnExternalDisplay else { return false }
        default: return false
        }

        // Option alone opens System Settings; leave that and other shortcuts to macOS.
        let modifiers = key.modifierFlags.intersection([.option, .shift, .command, .control])
        let isFine = modifiers == [.option, .shift]
        guard isFine || modifiers.isDisjoint(with: [.option, .command, .control]) else { return false }
        guard isDown else { return true }

        let step = isFine ? 1.0 / 64 : 1.0 / 16
        switch code {
        case 0: volume.setVolume(volume.volume + step)
        case 1: volume.setVolume(volume.volume - step, unmute: false)
        case 2: brightness.setBrightness(brightness.brightness + step)
        case 3: brightness.setBrightness(brightness.brightness - step)
        default: if !isRepeat { volume.toggleMute() }
        }
        if code == 2 || code == 3 {
            hud.show(icon: "sun.max.fill", level: brightness.brightness, name: "Brightness")
        } else {
            hud.show(icon: speakerIcon(volume: volume.volume, isMuted: volume.isMuted),
                     level: volume.isMuted ? 0 : volume.volume, name: volume.deviceName)
        }
        return true
    }

    /// On the MacBook's own screen the brightness keys should keep doing what they always do.
    private var pointerIsOnExternalDisplay: Bool {
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }),
              let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        else { return false }
        return CGDisplayIsBuiltin(id) == 0
    }
}
