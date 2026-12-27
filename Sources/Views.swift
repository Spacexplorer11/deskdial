import ServiceManagement
import SwiftUI

func speakerIcon(volume: Double, isMuted: Bool) -> String {
    if isMuted || volume == 0 { return "speaker.slash.fill" }
    if volume < 0.34 { return "speaker.wave.1.fill" }
    return volume < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
}

struct MenuView: View {
    @ObservedObject var model: VolumeModel
    @ObservedObject var brightness: BrightnessModel
    @ObservedObject var keys: MediaKeys

    var body: some View {
        MenuContent(
            status: model.status, deviceName: model.deviceName, isMuted: model.isMuted,
            volume: Binding(get: { model.volume }, set: { model.setVolume($0) }),
            hasBrightness: brightness.isAvailable, brightnessFailed: brightness.failed,
            brightness: Binding(get: { brightness.brightness }, set: { brightness.setBrightness($0) }),
            keysWork: keys.isRunning,
            toggleMute: model.toggleMute, retry: { model.refresh(force: true) },
            allowKeys: keys.askForPermission)
    }
}

/// Plain values only, so every state can be drawn without touching the sound.
struct MenuContent: View {
    let status: VolumeModel.Status
    let deviceName: String
    let isMuted: Bool
    @Binding var volume: Double
    let hasBrightness: Bool
    let brightnessFailed: Bool
    @Binding var brightness: Double
    let keysWork: Bool
    let toggleMute: () -> Void
    let retry: () -> Void
    let allowKeys: () -> Void

    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(deviceName.isEmpty ? "DeskDial" : deviceName).font(.headline).lineLimit(1)
                Spacer()
                if status == .active {
                    Text(isMuted ? "Muted" : "\(Int((volume * 100).rounded()))%")
                        .foregroundStyle(.secondary).monospacedDigit()
                }
            }
            content
            if hasBrightness {
                HStack(spacing: 10) {
                    Image(systemName: "sun.max.fill").frame(width: 22)
                    Slider(value: $brightness, in: 0...1).accessibilityLabel("Brightness")
                }
                if brightnessFailed {
                    Text("macOS didn't accept the brightness change.").foregroundStyle(.secondary)
                }
            }
            if !keysWork, status == .active || hasBrightness {
                notice("Allow Accessibility to use your keyboard's volume and brightness keys.", button: "Allow…", action: allowKeys)
            }
            Divider()
            HStack {
                Toggle("Open at login", isOn: $opensAtLogin)
                    .toggleStyle(.checkbox)
                    .onChange(of: opensAtLogin) { _, enabled in setOpensAtLogin(enabled) }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
        }
        .padding(14)
        .frame(width: 290)
    }

    @ViewBuilder private var content: some View {
        switch status {
        case .active:
            HStack(spacing: 10) {
                Button(action: toggleMute) {
                    Image(systemName: speakerIcon(volume: volume, isMuted: isMuted)).frame(width: 22)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isMuted ? "Unmute" : "Mute")
                Slider(value: $volume, in: 0...1).accessibilityLabel("Volume")
            }
        case .starting:
            Text("Starting…").foregroundStyle(.secondary)
        case .builtIn:
            Text("macOS can already control this output. Use its own volume slider and keys.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        case .noOutput:
            Text("No sound output found.").foregroundStyle(.secondary)
        case .needsPermission:
            notice("DeskDial needs System Audio Recording permission to turn the sound down. Nothing is saved.",
                   button: "Open Settings…") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_ScreenCapture")!)
            }
        case .failed(let message):
            notice("\(message). Sound is playing at full volume.", button: "Try Again", action: retry)
        }
    }

    private func notice(_ text: String, button: String, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button(button, action: action)
        }
    }

    private func setOpensAtLogin(_ enabled: Bool) {
        let service = SMAppService.mainApp
        guard enabled != (service.status == .enabled) else { return }
        try? enabled ? service.register() : service.unregister()
        opensAtLogin = service.status == .enabled
    }
}

/// Shown briefly when a volume or brightness key is pressed, like the macOS one.
@MainActor
final class LevelHUD {
    private var panel: NSPanel?
    private var hideTask: Task<Void, Never>?

    func show(icon: String, level: Double, name: String) {
        let panel = panel ?? makePanel()
        self.panel = panel
        panel.contentView = NSHostingView(rootView: HUDView(icon: icon, level: level, name: name))
        if let screen = NSScreen.screens.first {
            let area = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: area.maxX - HUDView.size.width - 12, y: area.maxY - HUDView.size.height - 12))
        }
        panel.orderFrontRegardless()
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { panel.orderOut(nil) }
        }
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: HUDView.size),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        return panel
    }
}

struct HUDView: View {
    static let size = CGSize(width: 270, height: 62)
    let icon: String
    let level: Double
    let name: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 18)).frame(width: 26)
            VStack(alignment: .leading, spacing: 7) {
                Text(name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                ProgressView(value: level).progressViewStyle(.linear).tint(.primary)
            }
        }
        .padding(.horizontal, 16)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
