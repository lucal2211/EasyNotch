import AppKit
import CoreAudio
import CoreWLAN

/// System switches for the Tools tab. Each reads its current state, so the tiles stay right
/// when the setting is changed elsewhere.
final class QuickToggles: ObservableObject {
    enum Toggle: String, CaseIterable, Identifiable {
        case darkMode, nightShift, wifi, microphone, desktopIcons, hiddenFiles

        var id: String { rawValue }

        var title: String {
            switch self {
            case .darkMode: return L("Dark Mode")
            case .nightShift: return L("Night Shift")
            case .wifi: return L("Wi-Fi")
            case .microphone: return L("Microphone")
            case .desktopIcons: return L("Desktop Icons")
            case .hiddenFiles: return L("Hidden Files")
            }
        }

        func symbol(on: Bool) -> String {
            switch self {
            case .darkMode: return on ? "moon.fill" : "sun.max.fill"
            case .nightShift: return on ? "sun.horizon.fill" : "sun.horizon"
            case .wifi: return on ? "wifi" : "wifi.slash"
            case .microphone: return on ? "mic.fill" : "mic.slash.fill"
            case .desktopIcons: return on ? "menubar.dock.rectangle" : "rectangle.dashed"
            case .hiddenFiles: return on ? "eye.fill" : "eye.slash"
            }
        }
    }

    enum Action: String, CaseIterable, Identifiable {
        case displaySleep, screenSaver, emptyClipboard, ejectAll
        var id: String { rawValue }
        var title: String {
            switch self {
            case .displaySleep: return L("Display Off")
            case .screenSaver: return L("Screen Saver")
            case .emptyClipboard: return L("Clear Clipboard")
            case .ejectAll: return L("Eject Disks")
            }
        }
        var symbol: String {
            switch self {
            case .displaySleep: return "display"
            case .screenSaver: return "sparkles.tv"
            case .emptyClipboard: return "clipboard"
            case .ejectAll: return "eject.fill"
            }
        }
    }

    @Published private(set) var states: [Toggle: Bool] = [:]
    @Published private(set) var message: String?

    /// Input volume before muting, to restore it.
    private var savedInputVolume: Float32 = 0.75

    func refresh() {
        var new: [Toggle: Bool] = [:]
        CFPreferencesAppSynchronize(kCFPreferencesAnyApplication)
        new[.darkMode] = (CFPreferencesCopyAppValue("AppleInterfaceStyle" as CFString, kCFPreferencesAnyApplication) as? String) == "Dark"
        new[.nightShift] = NightShift.isEnabled
        new[.wifi] = CWWiFiClient.shared().interface()?.powerOn() ?? false
        new[.microphone] = !(InputVolume.get().map { $0 < 0.01 } ?? false)
        let finder = UserDefaults(suiteName: "com.apple.finder")
        new[.desktopIcons] = finder?.object(forKey: "CreateDesktop") as? Bool ?? true
        new[.hiddenFiles] = finder?.bool(forKey: "AppleShowAllFiles") ?? false
        if new != states { states = new }
    }

    func isOn(_ toggle: Toggle) -> Bool { states[toggle] ?? false }

    func toggle(_ toggle: Toggle) {
        let on = !isOn(toggle)
        switch toggle {
        case .darkMode:
            runAppleScript("tell application \"System Events\" to tell appearance preferences to set dark mode to \(on)")
        case .nightShift:
            if !NightShift.setEnabled(on) { flash(L("Night Shift isn't available.")) }
        case .wifi:
            do { try CWWiFiClient.shared().interface()?.setPower(on) } catch { flash(error.localizedDescription) }
        case .microphone:
            if on {
                InputVolume.set(savedInputVolume > 0.01 ? savedInputVolume : 0.75)
            } else {
                savedInputVolume = InputVolume.get() ?? 0.75
                InputVolume.set(0)
            }
        case .desktopIcons:
            finderDefault("CreateDesktop", on)
        case .hiddenFiles:
            finderDefault("AppleShowAllFiles", on)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.refresh() }
    }

    func perform(_ action: Action) {
        switch action {
        case .displaySleep:
            run("/usr/bin/pmset", ["displaysleepnow"])
        case .screenSaver:
            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Library/CoreServices/ScreenSaverEngine.app"))
        case .emptyClipboard:
            NSPasteboard.general.clearContents()
            flash(L("Clipboard cleared"))
        case .ejectAll:
            let volumes = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: [.volumeIsEjectableKey],
                                                                 options: [.skipHiddenVolumes]) ?? []
            let ejectable = volumes.filter { (try? $0.resourceValues(forKeys: [.volumeIsEjectableKey]).volumeIsEjectable) == true }
            var failed = 0
            for volume in ejectable {
                do { try NSWorkspace.shared.unmountAndEjectDevice(at: volume) } catch { failed += 1 }
            }
            flash(ejectable.isEmpty ? L("No disks to eject") : failed == 0 ? L("Disks ejected") : L("Some disks are in use"))
        }
    }

    // MARK: Helpers

    private func finderDefault(_ key: String, _ value: Bool) {
        run("/usr/bin/defaults", ["write", "com.apple.finder", key, "-bool", value ? "true" : "false"])
        run("/usr/bin/killall", ["Finder"])
    }

    private func runAppleScript(_ source: String) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var error: NSDictionary?
            NSAppleScript(source: source)?.executeAndReturnError(&error)
            if let error {
                let text = error[NSAppleScript.errorMessage] as? String ?? L("Not allowed")
                DispatchQueue.main.async { self?.flash(text) }
            }
            DispatchQueue.main.async { self?.refresh() }
        }
    }

    @discardableResult
    private func run(_ path: String, _ arguments: [String]) -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        do { try process.run() } catch { return -1 }
        process.waitUntilExit()
        return process.terminationStatus
    }

    private func flash(_ text: String) {
        message = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            if self?.message == text { self?.message = nil }
        }
    }
}

/// Night Shift through CoreBrightness (what Control Center uses).
private enum NightShift {
    private static let client: NSObject? = {
        dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_NOW)
        guard let type = NSClassFromString("CBBlueLightClient") as? NSObject.Type else { return nil }
        return type.init()
    }()

    /// The status struct starts with `BOOL active; BOOL enabled; …`.
    static var isEnabled: Bool {
        guard let client, client.responds(to: NSSelectorFromString("getBlueLightStatus:")) else { return false }
        var status = [UInt8](repeating: 0, count: 64)
        typealias Getter = @convention(c) (NSObject, Selector, UnsafeMutableRawPointer) -> Bool
        let selector = NSSelectorFromString("getBlueLightStatus:")
        let getter = unsafeBitCast(client.method(for: selector), to: Getter.self)
        let ok = status.withUnsafeMutableBytes { getter(client, selector, $0.baseAddress!) }
        return ok && status[1] != 0
    }

    static func setEnabled(_ on: Bool) -> Bool {
        let selector = NSSelectorFromString("setEnabled:")
        guard let client, client.responds(to: selector) else { return false }
        typealias Setter = @convention(c) (NSObject, Selector, Bool) -> Bool
        let setter = unsafeBitCast(client.method(for: selector), to: Setter.self)
        return setter(client, selector, on)
    }
}

/// Volume of the default input device (0 … 1).
private enum InputVolume {
    private static func device() -> AudioDeviceID? {
        var device = AudioDeviceID(kAudioObjectUnknown)
        try? CoreAudioUtil.read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultInputDevice, into: &device)
        return device == kAudioObjectUnknown ? nil : device
    }

    private static func address(_ element: UInt32 = kAudioObjectPropertyElementMain) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyVolumeScalar,
                                   mScope: kAudioDevicePropertyScopeInput, mElement: element)
    }

    static func get() -> Float32? {
        guard let device = device() else { return nil }
        for element in [kAudioObjectPropertyElementMain, 1] {
            var address = address(element)
            guard AudioObjectHasProperty(device, &address) else { continue }
            var value: Float32 = 0
            var size = UInt32(MemoryLayout<Float32>.size)
            if AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr { return value }
        }
        return nil
    }

    static func set(_ value: Float32) {
        guard let device = device() else { return }
        var value = value
        // Some microphones only have per-channel volume
        for element: UInt32 in [kAudioObjectPropertyElementMain, 1, 2] {
            var address = address(element)
            guard AudioObjectHasProperty(device, &address) else { continue }
            AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &value)
        }
    }
}
