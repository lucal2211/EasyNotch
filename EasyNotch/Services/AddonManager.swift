import AppKit

/// Optional companion apps that live in ~/Library/Application Support/EasyNotch/Add-ons.
/// Currently only EasyNotch Home (HomeKit). Apple grants the HomeKit entitlement on the Mac only to
/// development builds for registered Macs and App Store apps, so it can't be offered as a download;
/// see Addons/HomeKitHelper/README.md for building it with a paid developer account.
enum AddonManager {
    enum Addon: String, CaseIterable {
        case homeKit

        var bundleName: String {
            switch self {
            case .homeKit: return "EasyNotchHome.app"
            }
        }

        var bundleID: String {
            switch self {
            case .homeKit: return HomeKitProtocol.helperBundleID
            }
        }
    }

    static var directory: URL {
        HomeKitProtocol.supportDirectory.appendingPathComponent("Add-ons", isDirectory: true)
    }

    static func url(_ addon: Addon) -> URL {
        directory.appendingPathComponent(addon.bundleName)
    }

    static func isInstalled(_ addon: Addon) -> Bool {
        FileManager.default.fileExists(atPath: url(addon).path)
    }

    static func isRunning(_ addon: Addon) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: addon.bundleID).isEmpty
    }

    static func launch(_ addon: Addon) {
        guard isInstalled(addon), !isRunning(addon) else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        NSWorkspace.shared.openApplication(at: url(addon), configuration: configuration) { _, error in
            if let error { log.error("Add-on launch failed: \(error.localizedDescription, privacy: .public)") }
        }
    }

    static func quit(_ addon: Addon) {
        NSRunningApplication.runningApplications(withBundleIdentifier: addon.bundleID).forEach { $0.terminate() }
    }

    static func uninstall(_ addon: Addon) {
        quit(addon)
        try? FileManager.default.trashItem(at: url(addon), resultingItemURL: nil)
    }

    static func revealFolder() {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        NSWorkspace.shared.open(directory)
    }
}
