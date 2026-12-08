import AppKit
import Carbon.HIToolbox

/// The global shortcut that opens the notch.
enum HotKeyCombo: String, CaseIterable, Identifiable {
    case off, optionSpace, controlOptionSpace, commandShiftSpace, controlOptionN

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: return L("Off")
        case .optionSpace: return "⌥ Space"
        case .controlOptionSpace: return "⌃⌥ Space"
        case .commandShiftSpace: return "⌘⇧ Space"
        case .controlOptionN: return "⌃⌥ N"
        }
    }

    fileprivate var keyCode: UInt32 {
        self == .controlOptionN ? UInt32(kVK_ANSI_N) : UInt32(kVK_Space)
    }

    fileprivate var modifiers: UInt32 {
        switch self {
        case .off: return 0
        case .optionSpace: return UInt32(optionKey)
        case .controlOptionSpace, .controlOptionN: return UInt32(controlKey | optionKey)
        case .commandShiftSpace: return UInt32(cmdKey | shiftKey)
        }
    }
}

/// Registers one system-wide hotkey through Carbon (works without Accessibility access).
final class HotKeyService {
    var onPress: (() -> Void)?

    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private(set) var current: HotKeyCombo = .off

    func register(_ combo: HotKeyCombo) {
        guard combo != current else { return }
        unregister()
        current = combo
        guard combo != .off else { return }

        if handler == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, userData in
                guard let userData else { return noErr }
                let service = Unmanaged<HotKeyService>.fromOpaque(userData).takeUnretainedValue()
                DispatchQueue.main.async { service.onPress?() }
                return noErr
            }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
        }

        let id = EventHotKeyID(signature: OSType(0x454E4F54), id: 1) // "ENOT"
        RegisterEventHotKey(combo.keyCode, combo.modifiers, id, GetApplicationEventTarget(), 0, &hotKey)
    }

    private func unregister() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
        current = .off
    }
}
