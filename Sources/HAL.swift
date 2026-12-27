import CoreAudio
import Foundation

/// Small typed wrappers around Core Audio's property calls.
enum HAL {
    static let system = AudioObjectID(kAudioObjectSystemObject)

    static func address(_ selector: AudioObjectPropertySelector,
                        _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                        _ element: UInt32 = kAudioObjectPropertyElementMain) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
    }

    private static func read<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ initial: T) -> T? {
        var address = address(selector)
        var value = initial
        var size = UInt32(MemoryLayout<T>.size)
        let status = withUnsafeMutablePointer(to: &value) {
            AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0)
        }
        return status == noErr ? value : nil
    }

    static func uint32(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32? {
        read(object, selector, UInt32(0))
    }

    static func string(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        read(object, selector, Unmanaged<CFString>?.none)??.takeRetainedValue() as String?
    }

    static func sampleRate(_ device: AudioObjectID) -> Double? {
        read(device, kAudioDevicePropertyNominalSampleRate, Double(0))
    }

    static func defaultOutput() -> AudioObjectID? {
        uint32(system, kAudioHardwarePropertyDefaultOutputDevice).flatMap { $0 == kAudioObjectUnknown ? nil : $0 }
    }

    static func processObject(for pid: pid_t) -> AudioObjectID? {
        var address = address(kAudioHardwarePropertyTranslatePIDToProcessObject)
        var pid = pid
        var object = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(system, &address, UInt32(MemoryLayout<pid_t>.size), &pid, &size, &object)
        return status == noErr && object != kAudioObjectUnknown ? object : nil
    }

    /// Whether macOS can already change this device's volume by itself.
    static func hasVolumeControl(_ device: AudioObjectID) -> Bool {
        (UInt32(0)...2).contains { element in
            var address = address(kAudioDevicePropertyVolumeScalar, kAudioObjectPropertyScopeOutput, element)
            var settable = DarwinBoolean(false)
            return AudioObjectHasProperty(device, &address)
                && AudioObjectIsPropertySettable(device, &address, &settable) == noErr && settable.boolValue
        }
    }
}

/// Calls `handler` on the main thread when a property changes, until it is released.
final class HALListener {
    private let object: AudioObjectID
    private var address: AudioObjectPropertyAddress
    private let block: AudioObjectPropertyListenerBlock

    init(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, handler: @escaping @MainActor () -> Void) {
        self.object = object
        address = HAL.address(selector)
        block = { _, _ in MainActor.assumeIsolated { handler() } }
        AudioObjectAddPropertyListenerBlock(object, &address, .main, block)
    }

    deinit {
        AudioObjectRemovePropertyListenerBlock(object, &address, .main, block)
    }
}

/// System Audio Recording permission. Apple has no public way to check it, and without it a tap
/// delivers silence while still muting the original, so we must know before creating one.
enum AudioPermission {
    enum Status { case allowed, denied, undecided }

    private typealias Preflight = @convention(c) (CFString, CFDictionary?) -> Int32
    private typealias Request = @convention(c) (CFString, CFDictionary?, @escaping @convention(block) (Bool) -> Void) -> Void
    private static let service = "kTCCServiceAudioCapture" as CFString
    private static let library = dlopen("/System/Library/PrivateFrameworks/TCC.framework/Versions/A/TCC", RTLD_NOW)

    /// nil when a macOS update has removed the function.
    static var status: Status? {
        guard let library, let symbol = dlsym(library, "TCCAccessPreflight") else { return nil }
        switch unsafeBitCast(symbol, to: Preflight.self)(service, nil) {
        case 0: return .allowed
        case 1: return .denied
        default: return .undecided
        }
    }

    static func request(completion: @escaping @MainActor () -> Void) {
        guard let library, let symbol = dlsym(library, "TCCAccessRequest") else { return }
        unsafeBitCast(symbol, to: Request.self)(service, nil) { _ in
            DispatchQueue.main.async { completion() }
        }
    }
}
