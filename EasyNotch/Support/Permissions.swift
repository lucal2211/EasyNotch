import AppKit
import ApplicationServices

enum Permissions {
    /// Accessibility is needed for the media key tap (HUD) and for reading notification banners.
    static var hasAccessibility: Bool { AXIsProcessTrusted() }

    static func requestAccessibility() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    static func openAccessibilitySettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    }

    static func openCalendarSettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")
    }

    static var hasScreenRecording: Bool { CGPreflightScreenCaptureAccess() }
    static func requestScreenRecording() {
        if !CGRequestScreenCaptureAccess() { open("x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") }
    }

    static func openMicrophoneSettings() { open("x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") }
    static func openAudioCaptureSettings() { open("x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture") }
    static func openFullDiskAccessSettings() { open("x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") }

    /// macOS keeps the Focus state in a file only readable with Full Disk Access.
    static var hasFullDiskAccess: Bool {
        FileManager.default.isReadableFile(atPath: NSHomeDirectory() + "/Library/DoNotDisturb/DB/Assertions.json")
    }

    private static func open(_ string: String) {
        if let url = URL(string: string) { NSWorkspace.shared.open(url) }
    }
}
