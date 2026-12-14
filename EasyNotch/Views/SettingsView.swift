import SwiftUI
import Combine
import ServiceManagement

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettings().tabItem { Label(L("General"), systemImage: "gearshape") }
            FeatureSettings().tabItem { Label(L("Features"), systemImage: "square.grid.2x2") }
            AISettings().tabItem { Label(L("AI"), systemImage: "sparkles") }
            SmartHomeSettings().tabItem { Label(L("Smart Home"), systemImage: "house") }
            PermissionSettings().tabItem { Label(L("Permissions"), systemImage: "lock.shield") }
        }
        .frame(width: 560, height: 560)
    }
}

private struct GeneralSettings: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var weather: WeatherService
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var language = AppLanguage.current
    @State private var languageChanged = false

    var body: some View {
        Form {
            Section {
                Picker(L("Style"), selection: $settings.panelStyle) {
                    ForEach(PanelStyle.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                LabeledContent(L("Hover delay")) {
                    Slider(value: $settings.hoverDelay, in: 0...0.8, step: 0.05)
                    Text(String(format: "%.2f s", settings.hoverDelay)).monospacedDigit().frame(width: 52)
                }
                Toggle(L("Haptic feedback when opening"), isOn: $settings.hapticsEnabled)
                Picker(L("Shortcut to open the notch"), selection: $settings.hotKey) {
                    ForEach(HotKeyCombo.allCases) { Text($0.title).tag($0) }
                }
            }

            Section(L("Weather")) {
                TextField(L("City"), text: $settings.weatherCity, prompt: Text("Darmstadt"))
                    .onSubmit { weather.refresh() }
                if let current = weather.weather {
                    Text("\(current.place): \(Int(current.temperature.rounded()))°")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            Section {
                Picker(L("Language"), selection: $language) {
                    ForEach(AppLanguage.allCases) { Text($0.title).tag($0) }
                }
                .onChange(of: language) {
                    AppLanguage.current = language
                    languageChanged = true
                }
                if languageChanged {
                    HStack {
                        Text(L("Restart EasyNotch to apply the language.")).foregroundStyle(.secondary)
                        Spacer()
                        Button(L("Restart Now")) { AppDelegate.relaunch() }
                    }
                }
                Toggle(L("Launch at login"), isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) {
                        do {
                            if launchAtLogin { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        } catch {
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
            }

            Section {
                HStack {
                    Text("EasyNotch \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(L("Quit EasyNotch")) { NSApp.terminate(nil) }
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct FeatureSettings: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var calendar: CalendarService
    @EnvironmentObject var plugins: PluginService

    var body: some View {
        Form {
            Section(L("In the notch")) {
                Toggle(L("Now Playing"), isOn: $settings.nowPlayingEnabled)
                Toggle(L("Lyrics"), isOn: $settings.lyricsEnabled)
                if settings.lyricsEnabled {
                    Toggle(L("Lyrics in the closed notch"), isOn: $settings.lyricsInClosedNotch)
                }
                Toggle(L("Calendar"), isOn: $settings.calendarEnabled)
                Toggle(L("Reminders"), isOn: $settings.remindersEnabled)
                if settings.calendarEnabled {
                    Toggle(L("Next event in the closed notch"), isOn: $settings.nextEventInNotch)
                    if settings.nextEventInNotch {
                        Stepper(LF("Show %d minutes before", settings.nextEventLeadMinutes),
                                value: $settings.nextEventLeadMinutes, in: 1...60)
                    }
                }
                Toggle(L("Download progress"), isOn: $settings.downloadsEnabled)
                Toggle(L("Battery and charging"), isOn: $settings.batteryEnabled)
                Toggle(L("Volume and brightness display"), isOn: $settings.hudEnabled)
                Toggle(L("Hints for microphone, camera and Focus"), isOn: $settings.liveHintsEnabled)
            }
            if settings.calendarEnabled && !calendar.eventCalendars.isEmpty {
                CalendarPicker(title: L("Calendars"), sources: calendar.eventCalendars)
            }
            if settings.remindersEnabled && !calendar.reminderLists.isEmpty {
                CalendarPicker(title: L("Reminder lists"), sources: calendar.reminderLists)
            }
            Section(L("Tabs")) {
                Toggle(L("File shelf"), isOn: $settings.shelfEnabled)
                Toggle(L("Clipboard history"), isOn: $settings.clipboardEnabled)
                if settings.clipboardEnabled {
                    Stepper(LF("Keep %d items", settings.clipboardLimit), value: $settings.clipboardLimit, in: 10...200, step: 10)
                    Toggle(L("Skip passwords and API keys"), isOn: $settings.clipboardSkipSecrets)
                }
                Toggle(L("Tools (timer, keep awake, system, audio, text, mirror)"), isOn: $settings.toolsEnabled)
                Toggle(L("Smart Home and widgets"), isOn: $settings.smartEnabled)
                Toggle(L("Coding agents"), isOn: $settings.agentsEnabled)
                Toggle(L("AI chat"), isOn: $settings.chatEnabled)
                Toggle(L("Plugins"), isOn: $settings.pluginsEnabled)
                if settings.pluginsEnabled {
                    HStack {
                        Text(L("Scripts in the Plugins folder become cards in their own tab."))
                            .font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button(L("Open Folder")) { NSWorkspace.shared.open(PluginService.folder) }
                        Button(L("Add Example")) { plugins.createExample() }
                    }
                }
            }
            Section(L("Focus")) {
                Stepper(LF("Focus: %d min", settings.focusWorkMinutes), value: $settings.focusWorkMinutes, in: 5...120, step: 5)
                Stepper(LF("Short break: %d min", settings.focusShortBreakMinutes), value: $settings.focusShortBreakMinutes, in: 1...30)
                Stepper(LF("Long break: %d min", settings.focusLongBreakMinutes), value: $settings.focusLongBreakMinutes, in: 5...60, step: 5)
                Stepper(LF("Long break after %d focus blocks", settings.focusSessionsBeforeLongBreak),
                        value: $settings.focusSessionsBeforeLongBreak, in: 2...8)
                Toggle(L("Start the next block automatically"), isOn: $settings.focusAutoContinue)
                TextField(L("Shortcut when focus starts"), text: $settings.focusShortcutOn, prompt: Text(L("Name of a shortcut")))
                TextField(L("Shortcut when focus ends"), text: $settings.focusShortcutOff, prompt: Text(L("Name of a shortcut")))
                Text(L("Optional: Shortcuts to run, e.g. one that turns on a Focus mode with “Set Focus”."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section(L("Captions and lectures")) {
                Picker(L("Language"), selection: $settings.transcriptionLanguage) {
                    Text(L("System")).tag("")
                    Text("Deutsch").tag("de-DE")
                    Text("English (US)").tag("en-US")
                    Text("English (UK)").tag("en-GB")
                }
                Toggle(L("Show captions below the notch"), isOn: $settings.captionsInNotch)
                HStack {
                    Text(L("Lectures are saved with transcript in Documents → EasyNotch Recordings."))
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button(L("Open Folder")) { NSWorkspace.shared.open(TranscriptionService.folder) }
                }
            }
            Section {
                Toggle(L("Notifications in the notch (experimental)"), isOn: $settings.notificationsEnabled)
                Text(L("Shows banners from WhatsApp, Messages and other apps in the notch and lets you reply while the banner is still on screen. Reads the banners through Accessibility; nothing leaves your Mac."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct AISettings: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var agents: AgentService
    @State private var apiKey = Keychain.read(ChatService.keychainAccount) ?? ""
    @State private var message: String?

    var body: some View {
        Form {
            Section(L("Coding agents")) {
                ForEach(AgentKind.allCases, id: \.self) { kind in
                    HStack {
                        Circle().fill(Color(nsColor: kind.color)).frame(width: 8, height: 8)
                        VStack(alignment: .leading) {
                            Text(kind.title)
                            Text(kind.hooksFile.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if agents.installed[kind] == true {
                            Label(L("Connected"), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                            Button(L("Remove")) { run { try agents.uninstall(kind) } }
                        } else {
                            Button(L("Connect")) { run { try agents.install(kind) } }
                                .disabled(!agents.isAgentPresent(kind))
                        }
                    }
                }
                Toggle(L("Answer permission requests in the notch"), isOn: $settings.approvalsEnabled)
                Text(L("Adds hooks to the agent's settings (a backup is written first). Codex asks you once to trust the new hooks: run /hooks in Codex or allow them in the Codex app."))
                    .font(.caption).foregroundStyle(.secondary)
                if !Bundle.main.bundlePath.hasPrefix("/Applications") {
                    Text(L("Move EasyNotch to Applications before connecting, the hooks point to this copy of the app."))
                        .font(.caption).foregroundStyle(.orange)
                }
                if let message {
                    Text(message).font(.caption).foregroundStyle(.red)
                }
            }

            Section(L("AI chat")) {
                SecureField(L("Anthropic API key"), text: $apiKey)
                    .onSubmit { Keychain.write(apiKey, account: ChatService.keychainAccount) }
                    .onChange(of: apiKey) { Keychain.write(apiKey, account: ChatService.keychainAccount) }
                TextField(L("Model"), text: $settings.chatModel)
                Text(L("The key is stored in your keychain. Create one at console.anthropic.com."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func run(_ action: () throws -> Void) {
        do {
            try action()
            message = nil
        } catch {
            message = error.localizedDescription
        }
    }
}

private struct PermissionSettings: View {
    @EnvironmentObject var calendar: CalendarService
    @State private var accessibility = Permissions.hasAccessibility
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            Section {
                permissionRow(L("Accessibility"),
                              L("Needed for the volume/brightness display and notifications."),
                              granted: accessibility) {
                    Permissions.requestAccessibility()
                    Permissions.openAccessibilitySettings()
                }
                permissionRow(L("Calendar"), L("Needed to show your upcoming events."),
                              granted: calendar.status == .fullAccess) {
                    if calendar.status == .notDetermined { calendar.requestAccess() } else { Permissions.openCalendarSettings() }
                }
            }
            Section {
                Text(L("EasyNotch is not signed by Apple. After installing a new version, remove EasyNotch under Accessibility and add it again."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onReceive(timer) { _ in accessibility = Permissions.hasAccessibility }
    }

    private func permissionRow(_ title: String, _ detail: String, granted: Bool, action: @escaping () -> Void) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(title)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if granted {
                Label(L("Allowed"), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
                Button(L("Allow…"), action: action)
            }
        }
    }
}

private struct SmartHomeSettings: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var homeShortcuts: HomeShortcutsService
    @EnvironmentObject var homeAssistant: HomeAssistantService
    @EnvironmentObject var widgets: CustomWidgetService
    @State private var token = Keychain.read(HomeAssistantService.tokenAccount) ?? ""

    var body: some View {
        Form {
            Section("Home Assistant") {
                TextField(L("Address"), text: $settings.homeAssistantURL, prompt: Text("http://homeassistant.local:8123"))
                SecureField(L("Long-lived access token"), text: $token)
                    .onChange(of: token) { Keychain.write(token, account: HomeAssistantService.tokenAccount) }
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("Entities")).font(.callout)
                    TextEditor(text: $settings.homeAssistantEntities)
                        .font(.system(size: 12, design: .monospaced))
                        .frame(height: 70)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))
                }
                Text(L("One entity ID per line, e.g. light.living_room, cover.terrace, camera.garage. Create the token in your Home Assistant profile under Security."))
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button(L("Test connection")) { homeAssistant.refresh() }
                    if let error = homeAssistant.error {
                        Text(error).font(.caption).foregroundStyle(.red)
                    } else if !homeAssistant.entities.isEmpty {
                        Text(LF("%d entities loaded", homeAssistant.entities.count)).font(.caption).foregroundStyle(.green)
                    }
                }
            }

            Section(L("HomeKit (through Shortcuts)")) {
                ForEach($homeShortcuts.tiles) { $tile in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Picker("", selection: $tile.symbol) {
                                ForEach(HomeShortcutTile.symbols, id: \.self) { Image(systemName: $0).tag($0) }
                            }
                            .labelsHidden().frame(width: 60)
                            TextField(L("Name"), text: $tile.name)
                            Button(role: .destructive) {
                                homeShortcuts.tiles.removeAll { $0.id == tile.id }
                            } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless)
                        }
                        Picker(L("On tap"), selection: $tile.shortcut) {
                            Text(L("Choose a shortcut")).tag("")
                            ForEach(shortcutChoices(tile.shortcut), id: \.self) { Text($0).tag($0) }
                        }
                        Picker(L("Status (optional)"), selection: $tile.statusShortcut) {
                            Text(L("None")).tag("")
                            ForEach(shortcutChoices(tile.statusShortcut), id: \.self) { Text($0).tag($0) }
                        }
                    }
                    .padding(.vertical, 3)
                }
                HStack {
                    Button {
                        homeShortcuts.tiles.append(HomeShortcutTile(name: L("New device"), shortcut: ""))
                    } label: { Label(L("Add HomeKit device"), systemImage: "plus") }
                    Spacer()
                    Button(L("Open Shortcuts")) {
                        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Shortcuts.app"))
                    }
                }
                Text(L("macOS only lets Apple-signed apps use HomeKit directly. In the Shortcuts app, create a shortcut with a Home action (e.g. toggle the living room light or run a scene) and pick it here. For a status, add a second shortcut that gets the accessory's state and ends with its value as text, e.g. “On”."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            .onAppear { homeShortcuts.loadAvailable() }

            #if PERSONAL
            GameServerSettings()
            #endif

            Section(L("Custom widgets")) {
                ForEach($widgets.widgets) { $widget in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            TextField(L("Name"), text: $widget.name)
                            Picker("", selection: $widget.kind) {
                                ForEach(CustomWidget.Kind.allCases) { Text($0.title).tag($0) }
                            }
                            .labelsHidden()
                            .frame(width: 170)
                            Button(role: .destructive) {
                                widgets.widgets.removeAll { $0.id == widget.id }
                            } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless)
                        }
                        TextField(widget.kind == .command ? L("Command, e.g. uptime") : L("Address, e.g. example.com"),
                                  text: $widget.value)
                            .font(.system(size: 12, design: .monospaced))
                        Stepper(LF("Every %d s", Int(widget.interval)), value: $widget.interval, in: 10...3600, step: 10)
                            .font(.caption)
                    }
                    .padding(.vertical, 4)
                }
                Button {
                    widgets.widgets.append(CustomWidget(name: L("New widget"), kind: .url, value: ""))
                } label: { Label(L("Add widget"), systemImage: "plus") }
                Text(L("Commands run with your user rights in zsh. Only add commands you trust."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

extension SmartHomeSettings {
    /// All shortcuts, plus the current choice if it has been renamed or deleted since.
    func shortcutChoices(_ current: String) -> [String] {
        var list = homeShortcuts.available
        if !current.isEmpty && !list.contains(current) { list.insert(current, at: 0) }
        return list
    }
}

/// One toggle per calendar, grouped by account (iCloud, Google, subscriptions …).
private struct CalendarPicker: View {
    let title: String
    let sources: [CalendarService.Source]
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        let accounts = Dictionary(grouping: sources, by: \.account)
        Section {
            ForEach(accounts.keys.sorted(), id: \.self) { account in
                if !account.isEmpty {
                    Text(account).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
                ForEach(accounts[account] ?? []) { source in
                    Toggle(isOn: binding(for: source.id)) {
                        HStack(spacing: 8) {
                            Circle().fill(Color(nsColor: source.color)).frame(width: 10, height: 10)
                            Text(source.title)
                        }
                    }
                }
            }
        } header: {
            HStack {
                Text(title)
                Spacer()
                Button(L("All")) { setAll(true) }.buttonStyle(.link).font(.caption)
                Button(L("None")) { setAll(false) }.buttonStyle(.link).font(.caption)
            }
        }
    }

    private func binding(for id: String) -> Binding<Bool> {
        Binding(get: { !settings.hiddenCalendars.contains(id) },
                set: { on in
                    if on { settings.hiddenCalendars.remove(id) } else { settings.hiddenCalendars.insert(id) }
                })
    }

    private func setAll(_ on: Bool) {
        let ids = Set(sources.map(\.id))
        if on { settings.hiddenCalendars.subtract(ids) } else { settings.hiddenCalendars.formUnion(ids) }
    }
}
