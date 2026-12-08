import AppKit
import CoreAudio
import AudioToolbox

// MARK: - Volume (Core Audio)

enum Volume {
    static var defaultOutputDevice: AudioDeviceID? {
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        return status == noErr && device != 0 ? device : nil
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector,
                                   mScope: kAudioDevicePropertyScopeOutput,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    /// False e.g. for HDMI outputs, where macOS can't change the volume.
    static var isSettable: Bool {
        guard let device = defaultOutputDevice else { return false }
        var address = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
        var settable: DarwinBoolean = false
        guard AudioObjectHasProperty(device, &address),
              AudioObjectIsPropertySettable(device, &address, &settable) == noErr else { return false }
        return settable.boolValue
    }

    static var level: Float {
        get {
            guard let device = defaultOutputDevice else { return 0 }
            var value = Float32(0)
            var size = UInt32(MemoryLayout<Float32>.size)
            var address = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
            AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value)
            return value
        }
        set {
            guard let device = defaultOutputDevice else { return }
            var value = Float32(min(max(newValue, 0), 1))
            var address = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
            AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &value)
        }
    }

    static var isMuted: Bool {
        get {
            guard let device = defaultOutputDevice else { return false }
            var value = UInt32(0)
            var size = UInt32(MemoryLayout<UInt32>.size)
            var address = address(kAudioDevicePropertyMute)
            AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value)
            return value != 0
        }
        set {
            guard let device = defaultOutputDevice else { return }
            var value = UInt32(newValue ? 1 : 0)
            var address = address(kAudioDevicePropertyMute)
            AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
        }
    }
}

// MARK: - Brightness (private DisplayServices, built-in display)

enum Brightness {
    private typealias GetFunction = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetFunction = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private static let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
    private static let getFunction: GetFunction? = dlsym(handle, "DisplayServicesGetBrightness")
        .map { unsafeBitCast($0, to: GetFunction.self) }
    private static let setFunction: SetFunction? = dlsym(handle, "DisplayServicesSetBrightness")
        .map { unsafeBitCast($0, to: SetFunction.self) }

    private static var builtInDisplay: CGDirectDisplayID? {
        var count: UInt32 = 0
        CGGetOnlineDisplayList(0, nil, &count)
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetOnlineDisplayList(count, &displays, &count)
        return displays.first { CGDisplayIsBuiltin($0) != 0 }
    }

    static var isAvailable: Bool { getFunction != nil && setFunction != nil && builtInDisplay != nil }

    static var level: Float {
        get {
            guard let getFunction, let display = builtInDisplay else { return 0 }
            var value: Float = 0
            _ = getFunction(display, &value)
            return value
        }
        set {
            guard let setFunction, let display = builtInDisplay else { return }
            _ = setFunction(display, min(max(newValue, 0), 1))
        }
    }
}

// MARK: - Media key tap

/// Intercepts the volume and brightness keys so EasyNotch can show its own HUD
/// instead of the macOS one. Needs Accessibility access.
final class MediaKeyTap {
    var onVolume: ((Float, Bool) -> Void)?
    var onBrightness: ((Float) -> Void)?

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    // NX_KEYTYPE_* codes from IOKit/hidsystem/ev_keymap.h
    private enum Key: Int {
        case soundUp = 0, soundDown = 1, brightnessUp = 2, brightnessDown = 3, mute = 7
    }

    var isRunning: Bool { tap != nil }

    func start() {
        guard tap == nil, Permissions.hasAccessibility else { return }
        let mask = CGEventMask(1 << 14) // NX_SYSDEFINED
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                          options: .defaultTap, eventsOfInterest: mask,
                                          callback: mediaKeyCallback,
                                          userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            NSLog("EasyNotch: could not create media key tap")
            return
        }
        self.tap = tap
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
    }

    fileprivate func reenable() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
    }

    /// Returns true if the event was handled and must not reach macOS.
    fileprivate func handle(keyCode: Int, isDown: Bool, modifiers: NSEvent.ModifierFlags) -> Bool {
        guard AppSettings.shared.hudEnabled, let key = Key(rawValue: keyCode) else { return false }

        // Option + Shift: fine steps, like macOS
        let fine = modifiers.contains(.option) && modifiers.contains(.shift)
        let step: Float = fine ? 1.0 / 64.0 : 1.0 / 16.0

        switch key {
        case .soundUp, .soundDown, .mute:
            guard Volume.isSettable else { return false }
            guard isDown else { return true }
            switch key {
            case .mute:
                Volume.isMuted.toggle()
            case .soundUp:
                Volume.isMuted = false
                Volume.level = Volume.level + step
            default:
                Volume.level = Volume.level - step
                if Volume.level <= 0.001 { Volume.isMuted = true }
            }
            onVolume?(Volume.level, Volume.isMuted)
            return true

        case .brightnessUp, .brightnessDown:
            guard Brightness.isAvailable else { return false }
            guard isDown else { return true }
            Brightness.level = Brightness.level + (key == .brightnessUp ? step : -step)
            onBrightness?(Brightness.level)
            return true
        }
    }
}

private let mediaKeyCallback: CGEventTapCallBack = { _, type, event, userInfo in
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let tap = Unmanaged<MediaKeyTap>.fromOpaque(userInfo).takeUnretainedValue()

    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        tap.reenable()
        return Unmanaged.passUnretained(event)
    }

    guard type.rawValue == 14, let nsEvent = NSEvent(cgEvent: event), nsEvent.subtype.rawValue == 8 else {
        return Unmanaged.passUnretained(event)
    }

    let data = nsEvent.data1
    let keyCode = (data & 0xFFFF_0000) >> 16
    let keyState = (data & 0xFF00) >> 8
    let isDown = keyState == 0x0A

    if tap.handle(keyCode: keyCode, isDown: isDown, modifiers: nsEvent.modifierFlags) {
        return nil
    }
    return Unmanaged.passUnretained(event)
}
