import AppKit
import SwiftUI
import Combine

final class AppDelegate: NSObject, NSApplicationDelegate {
    static let showNotification = Notification.Name("de.luca.easynotch.show")
    private let settings = AppSettings.shared
    private let viewModel = NotchViewModel()
    private let actions = NotchActions()

    private let nowPlaying = NowPlayingService()
    private let shelf = ShelfStore()
    private let clipboard = ClipboardStore()
    private let power = PowerService()
    private let calendar = CalendarService()
    private let notifications = NotificationMirror()
    private let agents = AgentService()
    private let usage = UsageService()
    private let chat = ChatService()
    private let mediaKeys = MediaKeyTap()
    private let audioOutput = AudioOutputService()

    private var panelController: NotchPanelController?
    private var settingsWindow: NSWindow?
    private var cancellables = Set<AnyCancellable>()
    private var permissionTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let root = NotchRootView()
            .environmentObject(viewModel)
            .environmentObject(settings)
            .environmentObject(actions)
            .environmentObject(nowPlaying)
            .environmentObject(shelf)
            .environmentObject(clipboard)
            .environmentObject(power)
            .environmentObject(calendar)
            .environmentObject(notifications)
            .environmentObject(agents)
            .environmentObject(usage)
            .environmentObject(chat)

        let controller = NotchPanelController(viewModel: viewModel, rootView: root, nowPlaying: nowPlaying)
        panelController = controller
        actions.makeKey = { [weak controller] in controller?.makeKey() }
        actions.openSettings = { [weak self] in self?.showSettings() }

        wireLiveActivities()
        applyFeatureSettings()

        // React to feature toggles
        settings.objectWillChange
            .debounce(for: .milliseconds(50), scheduler: RunLoop.main)
            .sink { [weak self] in self?.applyFeatureSettings() }
            .store(in: &cancellables)

        DistributedNotificationCenter.default().addObserver(self, selector: #selector(showRequested(_:)),
                                                            name: Self.showNotification, object: nil,
                                                            suspensionBehavior: .deliverImmediately)

        power.start()
        audioOutput.start()
        agents.start()

        if !Permissions.hasAccessibility && (settings.hudEnabled || settings.notificationsEnabled) {
            Permissions.requestAccessibility()
        }
        // Start the key tap as soon as Accessibility is granted
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            self?.applyFeatureSettings()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        nowPlaying.stop()
        mediaKeys.stop()
    }

    // MARK: Features

    private func applyFeatureSettings() {
        if settings.nowPlayingEnabled { nowPlaying.start() } else { nowPlaying.stop() }
        if settings.clipboardEnabled { clipboard.start() } else { clipboard.stop() }
        if settings.calendarEnabled && !calendarStarted {
            calendarStarted = true
            calendar.start()
        }
        if settings.hudEnabled && Permissions.hasAccessibility { mediaKeys.start() } else if !settings.hudEnabled { mediaKeys.stop() }
        if settings.notificationsEnabled { notifications.start() } else { notifications.stop() }
        if settings.agentsEnabled && !usageStarted {
            usageStarted = true
            usage.start()
        }
    }

    private var calendarStarted = false
    private var usageStarted = false

    private func wireLiveActivities() {
        mediaKeys.onVolume = { [weak self] level, muted in
            self?.viewModel.show(.volume(level: level, muted: muted), for: 1.5)
        }
        mediaKeys.onBrightness = { [weak self] level in
            self?.viewModel.show(.brightness(level: level), for: 1.5)
        }
        power.onPowerSourceChange = { [weak self] level, onAC in
            guard let self, self.settings.batteryEnabled else { return }
            self.viewModel.show(.power(level: level, charging: onAC), for: 3)
        }
        audioOutput.onChange = { [weak self] name, symbol in
            guard let self, self.settings.hudEnabled else { return }
            self.viewModel.show(.audioOutput(name: name, symbol: symbol), for: 2.5)
        }
        notifications.onNew = { [weak self] notification in
            guard let self, self.settings.notificationsEnabled, !self.viewModel.isExpanded else { return }
            self.viewModel.show(.notification(notification), for: 6)
        }
        agents.onAttention = { [weak self] session in
            guard let self, self.settings.agentsEnabled, !self.viewModel.isExpanded else { return }
            self.viewModel.show(.agent(session), for: session.status == .waiting ? 8 : 4)
        }
    }

    @objc private func showRequested(_ notification: Notification) {
        let value = notification.object as? String ?? "home"
        DispatchQueue.main.async {
            if value == "hide" {
                self.viewModel.isPinned = false
                self.viewModel.setExpanded(false)
            } else {
                if let tab = NotchTab(rawValue: value) { self.viewModel.tab = tab }
                self.viewModel.isPinned = true
                self.viewModel.setExpanded(true)
            }
        }
    }

    // MARK: Settings window

    func showSettings() {
        viewModel.setExpanded(false)
        if settingsWindow == nil {
            let view = SettingsView()
                .environmentObject(settings)
                .environmentObject(agents)
                .environmentObject(calendar)
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = L("EasyNotch Settings")
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        agents.refreshInstalled()
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    static func relaunch() {
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }
}
