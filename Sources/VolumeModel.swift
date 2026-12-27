import AppKit
import CoreAudio

/// The volume shown in the menu, and the decision about when the tap should run.
@MainActor
final class VolumeModel: ObservableObject {
    enum Status: Equatable {
        case starting
        case active
        /// macOS can change this output's volume itself, so we stay out of the way.
        case builtIn
        case needsPermission
        case noOutput
        case failed(String)
    }

    @Published private(set) var status = Status.starting
    @Published private(set) var deviceName = ""
    @Published private(set) var volume: Double
    @Published private(set) var isMuted: Bool

    private let engine = TapEngine()
    private var deviceUID: String?
    private var listeners: [HALListener] = []
    private var rateListener: HALListener?
    private var timer: Timer?
    private var attempt = 0
    private var askedForPermission = false
    private var lastCallbackCount: UInt64 = 0
    private var releasedAfterSound: UInt64?

    init() {
        let defaults = UserDefaults.standard
        volume = defaults.object(forKey: "volume") as? Double ?? 1
        isMuted = defaults.bool(forKey: "muted")
        applyGain()
    }

    func start() {
        listeners = [
            HALListener(HAL.system, kAudioHardwarePropertyDefaultOutputDevice) { [weak self] in self?.refresh() },
            HALListener(HAL.system, kAudioHardwarePropertyServiceRestarted) { [weak self] in self?.refresh(force: true) },
        ]
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            // The monitor needs a moment to come back.
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self?.refresh(force: true) }
        }
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        refresh()
    }

    func shutDown() {
        engine.stopAndWait()
    }

    // MARK: - Volume

    /// Moving the slider or pressing volume up unmutes, as macOS does.
    func setVolume(_ value: Double, unmute: Bool = true) {
        volume = min(max(value, 0), 1)
        if unmute { isMuted = false }
        applyGain()
    }

    func toggleMute() {
        isMuted.toggle()
        applyGain()
    }

    private func applyGain() {
        // Squared, because loudness is not linear: half way sounds about half as loud.
        RenderSetGain(engine.render, isMuted ? 0 : Float(volume * volume))
        UserDefaults.standard.set(volume, forKey: "volume")
        UserDefaults.standard.set(isMuted, forKey: "muted")
    }

    // MARK: - Following the output device

    func refresh(force: Bool = false) {
        guard let device = HAL.defaultOutput(), let uid = HAL.string(device, kAudioDevicePropertyDeviceUID) else {
            stop(.noOutput)
            return
        }
        deviceName = HAL.string(device, kAudioObjectPropertyName) ?? "Output"
        if HAL.hasVolumeControl(device) {
            stop(.builtIn)
            return
        }
        switch AudioPermission.status {
        case .undecided where !askedForPermission:
            askedForPermission = true
            AudioPermission.request { [weak self] in self?.refresh() }
            stop(.needsPermission)
            return
        case .undecided, .denied:
            stop(.needsPermission)
            return
        case .allowed, nil:
            break
        }
        if !force, uid == deviceUID, status == .active || status == .starting { return }

        deviceUID = uid
        status = .starting
        rateListener = HALListener(device, kAudioDevicePropertyNominalSampleRate) { [weak self] in self?.refresh(force: true) }
        attempt += 1
        let thisAttempt = attempt
        engine.start(deviceUID: uid) { [weak self] error in
            // A newer start or stop has replaced this one.
            guard let self, self.attempt == thisAttempt else { return }
            self.releasedAfterSound = nil
            self.status = error.map { .failed($0.localizedDescription) } ?? .active
        }
    }

    private func stop(_ newStatus: Status) {
        if deviceUID != nil {
            attempt += 1
            deviceUID = nil
            rateListener = nil
            engine.stop()
        }
        if status != newStatus { status = newStatus }
    }

    private func tick() {
        if status == .needsPermission, AudioPermission.status == .allowed { refresh() }
        guard status == .active else { return }
        if AudioPermission.status == .denied {
            refresh()
            return
        }

        let count = RenderCallbackCount(engine.render)
        let isRunning = count != lastCallbackCount
        lastCallbackCount = count
        let lastSound = RenderLastSound(engine.render)
        let now = mach_absolute_time()
        let quietSeconds = now > lastSound ? Double(now - lastSound) * Self.secondsPerTick : 0
        // Once per quiet spell: some apps keep a silent stream open and would restart it at once.
        if isRunning, quietSeconds > 5, releasedAfterSound != lastSound {
            releasedAfterSound = lastSound
            engine.releaseWhileIdle { [weak self] in self?.refresh(force: true) }
        }
    }

    private static let secondsPerTick: Double = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return Double(info.numer) / Double(info.denom) / 1_000_000_000
    }()
}
