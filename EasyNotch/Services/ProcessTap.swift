import AppKit
import CoreAudio
import AVFoundation

/// Thin wrapper around Core Audio process taps (macOS 14.2+).
/// A tap captures the audio of some processes; it is placed in a private aggregate device
/// together with the current output device, and an IO block gets the tapped audio as input
/// and the output device's buffers as output.
final class ProcessTap {
    enum TapError: LocalizedError {
        case status(String, OSStatus)
        var errorDescription: String? {
            switch self {
            case .status(let step, let status): return "\(step) failed (\(status))"
            }
        }
    }

    typealias IOBlock = (_ input: UnsafePointer<AudioBufferList>, _ output: UnsafeMutablePointer<AudioBufferList>) -> Void

    private(set) var tapID = AudioObjectID(kAudioObjectUnknown)
    private(set) var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private let queue = DispatchQueue(label: "de.luca.easynotch.tap", qos: .userInteractive)

    /// Format of the tapped audio (float32, usually stereo).
    private(set) var format: AVAudioFormat?

    /// - Parameters:
    ///   - processes: Core Audio process objects to tap, or nil for all processes except `excluding`.
    ///   - mute: Silence the tapped processes on the speakers (we play them back ourselves).
    init(processes: [AudioObjectID]?, excluding: [AudioObjectID] = [], mute: Bool, block: @escaping IOBlock) throws {
        let description: CATapDescription
        if let processes {
            description = CATapDescription(stereoMixdownOfProcesses: processes)
        } else {
            description = CATapDescription(stereoGlobalTapButExcludeProcesses: excluding)
        }
        description.uuid = UUID()
        description.isPrivate = true
        description.muteBehavior = mute ? .mutedWhenTapped : .unmuted
        description.name = "EasyNotch"

        var tap = AudioObjectID(kAudioObjectUnknown)
        var status = AudioHardwareCreateProcessTap(description, &tap)
        guard status == noErr else { throw TapError.status("Creating the tap", status) }
        tapID = tap

        do {
            var asbd = AudioStreamBasicDescription()
            if (try? CoreAudioUtil.read(tap, kAudioTapPropertyFormat, into: &asbd)) != nil {
                format = AVAudioFormat(streamDescription: &asbd)
            }

            let outputUID = try CoreAudioUtil.deviceUID(CoreAudioUtil.defaultOutputDevice())
            let aggregate: [String: Any] = [
                kAudioAggregateDeviceNameKey: "EasyNotch Tap",
                kAudioAggregateDeviceUIDKey: "de.luca.easynotch.tap.\(UUID().uuidString)",
                kAudioAggregateDeviceMainSubDeviceKey: outputUID,
                kAudioAggregateDeviceIsPrivateKey: true,
                kAudioAggregateDeviceIsStackedKey: false,
                kAudioAggregateDeviceTapAutoStartKey: true,
                kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
                kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true,
                                                   kAudioSubTapUIDKey: description.uuid.uuidString]],
            ]
            var device = AudioObjectID(kAudioObjectUnknown)
            status = AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &device)
            guard status == noErr else { throw TapError.status("Creating the aggregate device", status) }
            aggregateID = device

            var proc: AudioDeviceIOProcID?
            status = AudioDeviceCreateIOProcIDWithBlock(&proc, device, queue) { _, input, _, output, _ in
                block(input, output)
            }
            guard status == noErr, let proc else { throw TapError.status("Creating the IO proc", status) }
            procID = proc

            status = AudioDeviceStart(device, proc)
            guard status == noErr else { throw TapError.status("Starting the device", status) }
        } catch {
            invalidate()
            throw error
        }
    }

    func invalidate() {
        if aggregateID != kAudioObjectUnknown {
            if let procID {
                AudioDeviceStop(aggregateID, procID)
                AudioDeviceDestroyIOProcID(aggregateID, procID)
            }
            AudioHardwareDestroyAggregateDevice(aggregateID)
            aggregateID = AudioObjectID(kAudioObjectUnknown)
        }
        procID = nil
        if tapID != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tapID)
            tapID = AudioObjectID(kAudioObjectUnknown)
        }
    }

    deinit { invalidate() }
}

enum CoreAudioUtil {
    static func address(_ selector: AudioObjectPropertySelector,
                        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    static func read<T: BitwiseCopyable>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, into value: inout T) throws {
        var address = address(selector)
        var size = UInt32(MemoryLayout<T>.size)
        let status = AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value)
        guard status == noErr else { throw ProcessTap.TapError.status("Reading property", status) }
    }

    static func readArray(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> [AudioObjectID] {
        var address = address(selector)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    static func readString(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = address(selector)
        var size = UInt32(MemoryLayout<CFString?>.size)
        var value: Unmanaged<CFString>?
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr,
              let string = value?.takeRetainedValue() else { return nil }
        return string as String
    }

    static func defaultOutputDevice() throws -> AudioDeviceID {
        var device = AudioDeviceID(kAudioObjectUnknown)
        try read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, into: &device)
        return device
    }

    static func deviceUID(_ device: AudioDeviceID) throws -> String {
        guard let uid = readString(device, kAudioDevicePropertyDeviceUID) else {
            throw ProcessTap.TapError.status("Reading the device UID", -1)
        }
        return uid
    }

    /// Core Audio's process objects for all processes that use audio.
    static func processObjects() -> [AudioObjectID] {
        readArray(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList)
    }

    static func pid(of process: AudioObjectID) -> pid_t? {
        var pid: pid_t = -1
        guard (try? read(process, kAudioProcessPropertyPID, into: &pid)) != nil, pid > 0 else { return nil }
        return pid
    }

    static func isRunningOutput(_ process: AudioObjectID) -> Bool {
        var running: UInt32 = 0
        guard (try? read(process, kAudioProcessPropertyIsRunningOutput, into: &running)) != nil else { return false }
        return running != 0
    }

    /// The process object of EasyNotch itself, so it can be left out of a global tap.
    static func ownProcessObject() -> AudioObjectID? {
        let own = ProcessInfo.processInfo.processIdentifier
        return processObjects().first { pid(of: $0) == own }
    }

    /// Runs the block whenever the default output device changes.
    static func observeDefaultOutput(_ block: @escaping () -> Void) {
        var address = address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { _, _ in block() }
    }
}
