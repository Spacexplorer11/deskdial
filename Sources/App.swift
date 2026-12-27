import SwiftUI

@main
struct DeskDialApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra {
            MenuView(model: delegate.model, brightness: delegate.brightness, keys: delegate.keys)
        } label: {
            MenuBarIcon(model: delegate.model)
        }
        .menuBarExtraStyle(.window)
    }
}

private struct MenuBarIcon: View {
    @ObservedObject var model: VolumeModel

    var body: some View {
        Image(systemName: model.status == .active ? speakerIcon(volume: model.volume, isMuted: model.isMuted) : "speaker.fill")
            .accessibilityLabel("DeskDial")
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = VolumeModel()
    let brightness = BrightnessModel()
    private(set) lazy var keys = MediaKeys(volume: model, brightness: brightness)

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.start()
        brightness.start()
        keys.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.shutDown()
    }
}
