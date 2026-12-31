import CoreAudio
import Foundation

/// Core Audio's process objects: which pids have audio and which are playing.
enum AudioProcesses {
    struct Entry { let object: AudioObjectID; let pid: pid_t; let playing: Bool }

    static let system = AudioObjectID(kAudioObjectSystemObject)

    static func all() -> [Entry] {
        objects(system, kAudioHardwarePropertyProcessObjectList).compactMap { object in
            guard let pid: pid_t = value(object, kAudioProcessPropertyPID) else { return nil }
            let playing: UInt32 = value(object, kAudioProcessPropertyIsRunningOutput) ?? 0
            return Entry(object: object, pid: pid, playing: playing != 0)
        }
    }

    static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    static func value<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> T? {
        var addr = address(selector)
        var size = UInt32(MemoryLayout<T>.size)
        let result = UnsafeMutablePointer<T>.allocate(capacity: 1)
        defer { result.deallocate() }
        guard AudioObjectGetPropertyData(object, &addr, 0, nil, &size, result) == noErr else { return nil }
        return result.pointee
    }

    static func objects(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> [AudioObjectID] {
        var addr = address(selector)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &addr, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(object, &addr, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    static func string(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var addr = address(selector)
        var size = UInt32(MemoryLayout<CFString?>.size)
        var value: Unmanaged<CFString>?
        guard AudioObjectGetPropertyData(object, &addr, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }
}

/// Silences some processes' audio output: a muted process tap, read by a private aggregate device
/// whose IO proc discards it. The sound comes back when this is torn down or the app quits.
@available(macOS 14.2, *)
final class ProcessMute {
    let objects: Set<AudioObjectID>
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var proc: AudioDeviceIOProcID?

    struct Failure: Error { let step: String; let status: OSStatus }

    init(objects: Set<AudioObjectID>) throws {
        self.objects = objects
        let description = CATapDescription(stereoMixdownOfProcesses: objects.sorted())
        description.uuid = UUID()
        description.name = "Port Monitor mute"
        description.isPrivate = true
        description.muteBehavior = .muted
        try check("create tap", AudioHardwareCreateProcessTap(description, &tap))

        var aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Port Monitor mute",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString,
                                               kAudioSubTapDriftCompensationKey: true]],
        ]
        // The aggregate runs on the output device's clock.
        if let output: AudioObjectID = AudioProcesses.value(AudioProcesses.system,kAudioHardwarePropertyDefaultSystemOutputDevice),
           let uid = AudioProcesses.string(output, kAudioDevicePropertyDeviceUID) {
            aggregate[kAudioAggregateDeviceMainSubDeviceKey] = uid
            aggregate[kAudioAggregateDeviceSubDeviceListKey] = [[kAudioSubDeviceUIDKey: uid]]
        }
        do {
            try check("create device", AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &device))
            try check("create IO proc", AudioDeviceCreateIOProcIDWithBlock(&proc, device, nil) { _, _, _, _, _ in })
            try check("start device", AudioDeviceStart(device, proc))
        } catch {
            tearDown()
            throw error
        }
    }

    deinit { tearDown() }

    private func check(_ step: String, _ status: OSStatus) throws {
        if status != noErr { throw Failure(step: step, status: status) }
    }

    private func tearDown() {
        if device != kAudioObjectUnknown {
            if let proc {
                AudioDeviceStop(device, proc)
                AudioDeviceDestroyIOProcID(device, proc)
            }
            AudioHardwareDestroyAggregateDevice(device)
            device = AudioObjectID(kAudioObjectUnknown)
        }
        proc = nil
        if tap != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tap)
            tap = AudioObjectID(kAudioObjectUnknown)
        }
    }
}
