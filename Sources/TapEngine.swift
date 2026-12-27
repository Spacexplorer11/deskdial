import CoreAudio
import Foundation

struct EngineError: LocalizedError {
    let step: String
    let status: OSStatus
    var errorDescription: String? { "\(step) failed (\(status))" }
}

/// Captures everything playing to one output device, mutes the original, and plays it back on the
/// same device at our gain. If the app quits or crashes, macOS removes the tap and sound plays
/// normally again.
///
/// Core Audio calls can block, so they all run on one serial queue.
final class TapEngine: @unchecked Sendable {
    let render = RenderCreate()
    private let queue = DispatchQueue(label: "deskdial.audio", qos: .userInitiated)
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var aggregate = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?

    func start(deviceUID: String, completion: @escaping @MainActor (Error?) -> Void) {
        queue.async {
            self.tearDown()
            var failure: Error?
            do {
                try self.setUp(deviceUID: deviceUID)
            } catch {
                self.tearDown()
                failure = error
            }
            DispatchQueue.main.async { completion(failure) }
        }
    }

    func stop() {
        queue.async { self.tearDown() }
    }

    /// For quitting: gives up after two seconds, since macOS cleans up after the process anyway.
    func stopAndWait() {
        let done = DispatchSemaphore(value: 0)
        queue.async {
            self.tearDown()
            done.signal()
        }
        _ = done.wait(timeout: .now() + 2)
    }

    /// Lets the device go idle after a quiet spell, so we don't keep the Mac awake. The tap's
    /// auto-start setting resumes it when something plays.
    func releaseWhileIdle(onFailure: @escaping @MainActor () -> Void) {
        queue.async {
            guard let procID = self.procID else { return }
            AudioDeviceStop(self.aggregate, procID)
            if AudioDeviceStart(self.aggregate, procID) != noErr {
                self.tearDown()
                DispatchQueue.main.async { onFailure() }
            }
        }
    }

    // MARK: - On the audio queue

    private func setUp(deviceUID: String) throws {
        // Without this exclusion we would capture our own output and feed it back.
        guard let ownProcess = HAL.processObject(for: getpid()) else {
            throw EngineError(step: "Finding our own audio process", status: kAudioHardwareUnspecifiedError)
        }
        let description = CATapDescription(excludingProcesses: [ownProcess], deviceUID: deviceUID, stream: 0)
        description.name = "DeskDial"
        description.isPrivate = true
        description.muteBehavior = .mutedWhenTapped
        try check("Creating the audio tap", AudioHardwareCreateProcessTap(description, &tap))
        guard let tapUID = HAL.string(tap, kAudioTapPropertyUID) else {
            throw EngineError(step: "Reading the audio tap", status: kAudioHardwareUnspecifiedError)
        }

        let composition: [String: Any] = [
            kAudioAggregateDeviceNameKey: "DeskDial",
            kAudioAggregateDeviceUIDKey: "deskdial.\(UUID().uuidString)",
            kAudioAggregateDeviceMainSubDeviceKey: deviceUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: deviceUID]],
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapUIDKey: tapUID,
                kAudioSubTapDriftCompensationKey: true,
            ]],
        ]
        try check("Creating the output", AudioHardwareCreateAggregateDevice(composition as CFDictionary, &aggregate))
        for _ in 0..<200 where HAL.uint32(aggregate, kAudioDevicePropertyDeviceIsAlive) != 1 {
            usleep(10_000)
        }

        RenderConfigure(render, HAL.sampleRate(aggregate) ?? 48_000)
        try check("Preparing playback", AudioDeviceCreateIOProcID(aggregate, RenderIOProc, UnsafeMutableRawPointer(render), &procID))
        try check("Starting playback", AudioDeviceStart(aggregate, procID))
    }

    private func tearDown() {
        if let procID {
            AudioDeviceStop(aggregate, procID)
            AudioDeviceDestroyIOProcID(aggregate, procID)
        }
        procID = nil
        if aggregate != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(aggregate) }
        aggregate = AudioObjectID(kAudioObjectUnknown)
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        tap = AudioObjectID(kAudioObjectUnknown)
    }

    private func check(_ step: String, _ status: OSStatus) throws {
        if status != noErr { throw EngineError(step: step, status: status) }
    }
}
