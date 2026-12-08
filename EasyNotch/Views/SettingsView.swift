import SwiftUI
import Combine
import ServiceManagement

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettings().tabItem { Label(L("General"), systemImage: "gearshape") }
            FeatureSettings().tabItem { Label(L("Features"), systemImage: "square.grid.2x2") }
            AISettings().tabItem { Label(L("AI"), systemImage: "sparkles") }
            PermissionSettings().tabItem { Label(L("Permissions"), systemImage: "lock.shield") }
        }
        .frame(width: 520, height: 470)
    }
}

private struct GeneralSettings: View {
    @EnvironmentObject var settings: AppSettings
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

    var body: some View {
        Form {
            Section(L("In the notch")) {
                Toggle(L("Now Playing"), isOn: $settings.nowPlayingEnabled)
                Toggle(L("Calendar"), isOn: $settings.calendarEnabled)
                Toggle(L("Battery and charging"), isOn: $settings.batteryEnabled)
                Toggle(L("Volume and brightness display"), isOn: $settings.hudEnabled)
            }
            Section(L("Tabs")) {
                Toggle(L("File shelf"), isOn: $settings.shelfEnabled)
                Toggle(L("Clipboard history"), isOn: $settings.clipboardEnabled)
                if settings.clipboardEnabled {
                    Stepper(LF("Keep %d items", settings.clipboardLimit), value: $settings.clipboardLimit, in: 10...200, step: 10)
                }
                Toggle(L("Coding agents"), isOn: $settings.agentsEnabled)
                Toggle(L("AI chat"), isOn: $settings.chatEnabled)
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
