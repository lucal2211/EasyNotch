import Foundation
import CoreAudio
import CoreMediaIO

/// Notices when the microphone or camera turns on or off, and the Focus mode.
final class DeviceActivityService {
    enum Event {
        case microphone(Bool)
        case camera(Bool)
        case focus(String?)
    }

    var onEvent: ((Event) -> Void)?
    /// Set while EasyNotch itself uses the device (dictation, mirror), so it doesn't announce itself.
    var ownMicrophoneUse = false
    var ownCameraUse = false

    private var timer: Timer?
    private var micOn = false
    private var cameraOn = false
    private var focus: String?
    private var tick = 0

    func start() {
        guard timer == nil else { return }
        micOn = Self.microphoneInUse()
        cameraOn = Self.cameraInUse()
        focus = Self.currentFocus()
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in self?.poll() }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func poll() {
        let mic = Self.microphoneInUse() && !ownMicrophoneUse
        if mic != micOn {
            micOn = mic
            onEvent?(.microphone(mic))
        }
        let camera = Self.cameraInUse() && !ownCameraUse
        if camera != cameraOn {
            cameraOn = camera
            onEvent?(.camera(camera))
        }
        // Focus every 3rd tick; needs Full Disk Access, silently skipped without it
        tick += 1
        if tick % 3 == 0 {
            let newFocus = Self.currentFocus()
            if newFocus != focus {
                focus = newFocus
                onEvent?(.focus(newFocus))
            }
        }
    }

    // MARK: Microphone

    static func microphoneInUse() -> Bool {
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr,
              device != 0 else { return false }

        var running = UInt32(0)
        size = UInt32(MemoryLayout<UInt32>.size)
        address.mSelector = kAudioDevicePropertyDeviceIsRunningSomewhere
        AudioObjectGetPropertyData(device, &address, 0, nil, &size, &running)
        return running != 0
    }

    // MARK: Camera

    static func cameraInUse() -> Bool {
        var address = CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
                                                mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                                mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(CMIOObjectID(kCMIOObjectSystemObject), &address, 0, nil, &size) == noErr,
              size > 0 else { return false }
        let count = Int(size) / MemoryLayout<CMIOObjectID>.size
        var devices = [CMIOObjectID](repeating: 0, count: count)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &address, 0, nil, size, &used, &devices) == noErr
        else { return false }

        for device in devices {
            var running: UInt32 = 0
            var runningAddress = CMIOObjectPropertyAddress(
                mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
                mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeWildcard),
                mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementWildcard))
            var runningUsed: UInt32 = 0
            if CMIOObjectGetPropertyData(device, &runningAddress, 0, nil, UInt32(MemoryLayout<UInt32>.size),
                                         &runningUsed, &running) == noErr, running != 0 {
                return true
            }
        }
        return false
    }

    // MARK: Focus

    /// Name of the active Focus mode. macOS only lets apps with Full Disk Access read this.
    static func currentFocus() -> String? {
        let base = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/DoNotDisturb/DB")
        guard let assertionsData = try? Data(contentsOf: base.appendingPathComponent("Assertions.json")),
              let assertions = try? JSONSerialization.jsonObject(with: assertionsData) as? [String: Any],
              let entries = (assertions["data"] as? [[String: Any]])?.first?["storeAssertionRecords"] as? [[String: Any]],
              let details = entries.last?["assertionDetails"] as? [String: Any],
              let modeID = details["assertionDetailsModeIdentifier"] as? String else { return nil }

        guard let configData = try? Data(contentsOf: base.appendingPathComponent("ModeConfigurations.json")),
              let config = try? JSONSerialization.jsonObject(with: configData) as? [String: Any],
              let modes = (config["data"] as? [[String: Any]])?.first?["modeConfigurations"] as? [String: Any],
              let mode = (modes[modeID] as? [String: Any])?["mode"] as? [String: Any],
              let name = mode["name"] as? String else { return L("Focus") }
        return name
    }
}
