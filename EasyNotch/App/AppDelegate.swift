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
    private let timer = TimerService()
    private let keepAwake = KeepAwakeService()
    private let stats = SystemStatsService()
    private let weather = WeatherService()
    private let lyrics = LyricsService()
    private let dictation = DictationService()
    private let homeAssistant = HomeAssistantService()
    private let widgets = CustomWidgetService()
    private let hotKey = HotKeyService()
    private let deviceActivity = DeviceActivityService()
    private let deviceActivityProxy = DeviceActivityProxy()
    private let focus = FocusService()
    private let notes = NotesStore()
    private let colors = ColorPickerService()
    private let appVolume = AppVolumeService()
    private let recorder = ScreenRecorder()
    private let downloads = DownloadMonitor()
    private let transcription = TranscriptionService()
    private let plugins = PluginService()
    private let homeShortcuts = HomeShortcutsService()
    private let todos = TodoStore()
    private let screenshots = ScreenshotWatcher()
    private let toggles = QuickToggles()
    private let batteries = DeviceBatteryService()
    private let homeKit = HomeKitService()
    private let show = ShowTimerService()
    #if PERSONAL
    // Local builds have personal integrations and their own signature: never replace them with a release
    private let updater = Updater(repository: "lucal2211/EasyNotch", canInstall: false)
    #else
    private let updater = Updater(repository: "lucal2211/EasyNotch")
    #endif
    #if PERSONAL
    private let gameServers = GameServerService()
    #endif
    private var persistentTimer: Timer?

    private var panelController: NotchPanelController?
    private var settingsWindow: NSWindow?
    private var cancellables = Set<AnyCancellable>()
    private var permissionTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        installEditMenu()
        let base = NotchRootView()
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
            .environmentObject(timer)
            .environmentObject(keepAwake)
            .environmentObject(stats)
            .environmentObject(weather)
            .environmentObject(lyrics)
            .environmentObject(dictation)
            .environmentObject(homeAssistant)
            .environmentObject(widgets)
            .environmentObject(deviceActivityProxy)
            .environmentObject(focus)
            .environmentObject(notes)
            .environmentObject(colors)
            .environmentObject(appVolume)
            .environmentObject(recorder)
            .environmentObject(downloads)
            .environmentObject(transcription)
            .environmentObject(plugins)
            .environmentObject(homeShortcuts)
            .environmentObject(todos)
            .environmentObject(toggles)
            .environmentObject(batteries)
            .environmentObject(homeKit)
            .environmentObject(show)
            .environmentObject(updater)
        #if PERSONAL
        let root = AnyView(base.environmentObject(gameServers))
        #else
        let root = AnyView(base)
        #endif

        deviceActivityProxy.service = deviceActivity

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
        #if PERSONAL
        gameServers.onChange = { [weak self] server, online in
            self?.viewModel.show(.hint(symbol: "server.rack", text: online ? "\(server.name) online" : "\(server.name) offline",
                                       tint: online ? .green : .red), for: 5)
        }
        gameServers.start()
        #endif
        // Saved per-app volumes apply as soon as those apps play
        if !appVolume.volumes.isEmpty { appVolume.start() }
        agents.start()
        weather.start()

        hotKey.onPress = { [weak self] in self?.toggleFromHotKey() }

        // Closed-notch content (music, lyrics, timer, dictation) is re-evaluated twice a second
        persistentTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.updatePersistent()
        }
        nowPlaying.$track
            .removeDuplicates { $0?.title == $1?.title && $0?.artist == $1?.artist }
            .sink { [weak self] track in self?.lyrics.update(for: track) }
            .store(in: &cancellables)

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
        keepAwake.deactivate()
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
        hotKey.register(settings.hotKey)
        if settings.smartEnabled { homeAssistant.startAlerts() } else { homeAssistant.stopAlerts() }
        if settings.smartEnabled && AddonManager.isInstalled(.homeKit) { homeKit.start() }
        if settings.checkForUpdates { updater.startAutomaticChecks() } else { updater.stopAutomaticChecks() }
        if settings.downloadsEnabled { downloads.start() } else { downloads.stop() }
        if settings.pluginsEnabled { plugins.start() } else { plugins.stop() }
        if settings.screenshotsToShelf { screenshots.start() } else { screenshots.stop() }
        if settings.liveHintsEnabled { deviceActivity.start() } else { deviceActivity.stop() }
        if settings.remindersEnabled && !remindersStarted {
            remindersStarted = true
            calendar.startReminders()
        }
        if weather.weather?.place.isEmpty ?? true, !settings.weatherCity.isEmpty, weatherCity != settings.weatherCity {
            weatherCity = settings.weatherCity
            weather.refresh()
        }
    }

    private var calendarStarted = false
    private var usageStarted = false
    private var remindersStarted = false
    private var weatherCity = ""

    /// What the closed notch shows when no live activity is running.
    private func updatePersistent() {
        // EasyNotch's own microphone use shouldn't trigger the "microphone on" hint
        deviceActivity.ownMicrophoneUse = dictation.isRecording
            || (transcription.isRunning && transcription.source == .microphone)
            || (recorder.isRecording && settings.screenRecordMicrophone)

        let new: PersistentActivity?
        if recorder.isRecording {
            new = .screenRecording
        } else if transcription.isRunning && settings.captionsInNotch {
            new = .captions
        } else if dictation.isRecording {
            new = .recording
        } else if show.isActive {
            new = .showTimer
        } else if timer.isActive {
            new = .timer
        } else if focus.isActive {
            new = .focus
        } else if settings.downloadsEnabled, let download = downloads.current {
            new = .download(download)
        } else if settings.calendarEnabled && settings.nextEventInNotch,
                  let event = calendar.upcoming(within: settings.nextEventLeadMinutes) {
            new = .nextEvent(event)
        } else if nowPlaying.showsInCollapsedNotch {
            var line: String?
            if settings.lyricsEnabled && settings.lyricsInClosedNotch, let track = nowPlaying.track, track.isPlaying {
                line = lyrics.line(at: track.position())
            }
            new = .nowPlaying(lyric: line)
        } else {
            new = nil
        }
        if viewModel.persistent != new {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { viewModel.persistent = new }
        }
    }

    private func toggleFromHotKey() {
        if viewModel.isExpanded {
            viewModel.isPinned = false
            viewModel.setExpanded(false)
            panelController?.giveUpKeyFocus()
        } else {
            viewModel.isPinned = true
            viewModel.setExpanded(true)
            panelController?.makeKey()
        }
    }

    private func wireLiveActivities() {
        // Scrolling over the closed notch changes the volume
        let scrollHandler: (NSEvent) -> Void = { [weak self] event in
            guard let self, self.settings.scrollForVolume, Volume.isSettable,
                  self.panelController?.isPointerOverClosedNotch == true else { return }
            let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY / 300 : event.scrollingDeltaY / 30
            guard abs(delta) > 0.001 else { return }
            // Natural scrolling: swiping up (negative delta) means louder
            let change = Float(event.isDirectionInvertedFromDevice ? -delta : delta)
            Volume.isMuted = false
            Volume.level = Volume.level + change
            self.mediaKeys.onVolume?(Volume.level, Volume.isMuted)
        }
        NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel, handler: scrollHandler)
        NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            scrollHandler(event)
            return event
        }
        screenshots.onNew = { [weak self] urls in
            guard let self, self.settings.screenshotsToShelf, self.settings.shelfEnabled else { return }
            self.shelf.add(urls)
            self.viewModel.show(.hint(symbol: "camera.viewfinder", text: L("Screenshot on the shelf"), tint: .white), for: 2.5)
        }
        if settings.screenshotsToShelf { screenshots.start() }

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
            guard let self, self.settings.agentsEnabled else { return }
            if session.approval != nil {
                // Permission requests even interrupt the open panel, they block the agent
                self.viewModel.setExpanded(false)
                self.viewModel.show(.approval(session), for: 55)
                self.panelController?.makeKey()
                return
            }
            guard !self.viewModel.isExpanded else { return }
            self.viewModel.show(.agent(session), for: session.status == .waiting ? 8 : 4)
        }
        timer.onFinished = { [weak self] in
            self?.viewModel.show(.hint(symbol: "timer", text: L("Time's up"), tint: .orange), for: 6)
            if AppSettings.shared.hapticsEnabled {
                NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
            }
        }
        focus.onPhaseFinished = { [weak self] _, next in
            guard let self else { return }
            let minutes: Int
            switch next {
            case .work: minutes = self.settings.focusWorkMinutes
            case .shortBreak: minutes = self.settings.focusShortBreakMinutes
            case .longBreak: minutes = self.settings.focusLongBreakMinutes
            }
            self.viewModel.show(.hint(symbol: next.symbol, text: "\(next.title) · \(minutes) min",
                                      tint: next.isBreak ? .green : .red), for: 5)
            if self.settings.hapticsEnabled {
                NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
            }
        }
        homeAssistant.onAlert = { [weak self] alert in
            guard let self else { return }
            if self.viewModel.isExpanded { self.viewModel.setExpanded(false) }
            self.viewModel.show(.camera(alert), for: 12)
            if self.settings.hapticsEnabled {
                NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
            }
        }
        homeKit.onEvent = { [weak self] event in
            guard let self, self.settings.homeKitAlerts, event.active, !self.viewModel.isExpanded else { return }
            let text: String
            switch event.kind {
            case "motion": text = L("Motion")
            case "contact": text = L("Opened")
            case "occupancy": text = L("Someone's there")
            case "leak": text = L("Leak!")
            default: text = event.kind
            }
            let symbol = event.kind == "contact" ? "door.left.hand.open" : event.kind == "leak" ? "drop.fill" : "figure.walk.motion"
            self.viewModel.show(.hint(symbol: symbol, text: "\(event.accessory): \(text)",
                                      tint: event.kind == "leak" ? .red : .blue), for: 5)
        }
        updater.onAvailable = { [weak self] release in
            self?.viewModel.show(.hint(symbol: "arrow.down.app.fill", text: LF("Update %@", release.version), tint: .green), for: 6)
        }
        recorder.onFinished = { [weak self] url in
            guard let self else { return }
            self.shelf.add([url])
            self.viewModel.show(.hint(symbol: "film", text: L("Saved to Shelf"), tint: .green), for: 3)
        }
        downloads.onFinished = { [weak self] url in
            guard let self, self.settings.downloadsEnabled, !self.viewModel.isExpanded else { return }
            self.viewModel.show(.hint(symbol: "arrow.down.circle.fill", text: url.lastPathComponent, tint: .blue), for: 3)
        }
        power.onLowBattery = { [weak self] level in
            guard let self, self.settings.batteryEnabled else { return }
            self.viewModel.show(.hint(symbol: level <= 10 ? "battery.0percent" : "battery.25percent",
                                      text: "\(level) %", tint: .red), for: 4)
        }
        deviceActivity.onEvent = { [weak self] event in
            guard let self, self.settings.liveHintsEnabled, !self.viewModel.isExpanded else { return }
            switch event {
            case .microphone(let on):
                self.viewModel.show(.hint(symbol: on ? "mic.fill" : "mic.slash.fill",
                                          text: on ? L("Mic on") : L("Mic off"), tint: on ? .orange : .white), for: 2.5)
            case .camera(let on):
                self.viewModel.show(.hint(symbol: on ? "video.fill" : "video.slash.fill",
                                          text: on ? L("Camera on") : L("Camera off"), tint: on ? .green : .white), for: 2.5)
            case .focus(let name):
                self.viewModel.show(.hint(symbol: name == nil ? "moon" : "moon.fill",
                                          text: name ?? L("Focus off"), tint: name == nil ? .white : .blue), for: 2.5)
            }
        }
    }

    @objc private func showRequested(_ notification: Notification) {
        let value = notification.object as? String ?? "home"
        DispatchQueue.main.async {
            if value.hasPrefix("click:") {
                let parts = value.dropFirst(6).split(separator: ",").compactMap { Double($0) }
                if parts.count == 2 { self.panelController?.debugClick(at: CGPoint(x: parts[0], y: parts[1])) }
            } else if value.hasPrefix("timer:") {
                let argument = String(value.dropFirst(6))
                if let minutes = Double(argument.replacingOccurrences(of: ",", with: ".")) {
                    self.timer.startTimer(minutes: minutes)
                } else {
                    self.timer.stop()
                }
            } else if value.hasPrefix("focus:") {
                if value == "focus:stop" { self.focus.stop() } else if !self.focus.isActive { self.focus.start() }
            } else if value == "hide" {
                self.viewModel.isPinned = false
                self.viewModel.setExpanded(false)
                self.panelController?.giveUpKeyFocus()
            } else {
                // "tools/focus" opens a section of the Tools tab
                let parts = value.split(separator: "/", maxSplits: 1).map(String.init)
                if parts.count == 2, parts[0] == NotchTab.tools.rawValue {
                    UserDefaults.standard.set(parts[1], forKey: "toolsSection")
                }
                if let tab = NotchTab(rawValue: parts.first ?? value) { self.viewModel.tab = tab }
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
                .environmentObject(widgets)
                .environmentObject(homeAssistant)
                .environmentObject(weather)
                .environmentObject(plugins)
                .environmentObject(homeShortcuts)
                .environmentObject(homeKit)
                .environmentObject(updater)
            #if PERSONAL
            let content = AnyView(view.environmentObject(gameServers))
            #else
            let content = AnyView(view)
            #endif
            let window = NSWindow(contentViewController: NSHostingController(rootView: content))
            window.title = L("EasyNotch Settings")
            window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.toolbarStyle = .unified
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

    /// Accessory apps have no menu bar, so ⌘X/⌘C/⌘V/⌘A have nothing to route through and text
    /// fields (e.g. the Home Assistant token) can't paste. A hidden main menu fixes that.
    private func installEditMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: L("Close Window"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        appMenu.addItem(withTitle: L("Quit EasyNotch"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: L("Edit"))
        edit.addItem(withTitle: L("Undo"), action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: L("Redo"), action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: L("Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: L("Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: L("Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: L("Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)
        NSApp.mainMenu = main
    }
}
