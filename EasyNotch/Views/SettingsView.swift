import SwiftUI
import Combine
import ServiceManagement
import AVFoundation

/// Settings in the style of System Settings: a sidebar of panes, each a grouped form.
struct SettingsView: View {
    enum Pane: String, CaseIterable, Identifiable {
        case general, appearance, behavior, tabs
        case music, calendar, liveActivities, shelf, tools
        case smartHome, ai, plugins
        case permissions, about

        var id: String { rawValue }

        var title: String {
            switch self {
            case .general: return L("General")
            case .appearance: return L("Appearance")
            case .behavior: return L("Behavior")
            case .tabs: return L("Tabs")
            case .music: return L("Music")
            case .calendar: return L("Calendar & Weather")
            case .liveActivities: return L("Closed Notch")
            case .shelf: return L("Shelf & Clipboard")
            case .tools: return L("Tools")
            case .smartHome: return L("Smart Home")
            case .ai: return L("AI & Agents")
            case .plugins: return L("Plugins")
            case .permissions: return L("Permissions")
            case .about: return L("About")
            }
        }

        var symbol: String {
            switch self {
            case .general: return "gearshape.fill"
            case .appearance: return "paintpalette.fill"
            case .behavior: return "cursorarrow.motionlines"
            case .tabs: return "rectangle.split.3x1.fill"
            case .music: return "music.note"
            case .calendar: return "calendar"
            case .liveActivities: return "capsule.fill"
            case .shelf: return "tray.full.fill"
            case .tools: return "wrench.and.screwdriver.fill"
            case .smartHome: return "house.fill"
            case .ai: return "sparkles"
            case .plugins: return "puzzlepiece.extension.fill"
            case .permissions: return "hand.raised.fill"
            case .about: return "info.circle.fill"
            }
        }

        var color: Color {
            switch self {
            case .general, .about: return .gray
            case .appearance: return .blue
            case .behavior: return .indigo
            case .tabs: return .purple
            case .music: return .pink
            case .calendar: return .red
            case .liveActivities: return .black
            case .shelf: return .teal
            case .tools: return .brown
            case .smartHome: return .orange
            case .ai: return .purple
            case .plugins: return .green
            case .permissions: return .blue
            }
        }

        static let groups: [[Pane]] = [
            [.general, .appearance, .behavior, .tabs],
            [.liveActivities, .music, .calendar, .shelf, .tools],
            [.smartHome, .ai, .plugins],
            [.permissions, .about],
        ]
    }

    @AppStorage("settingsPane") private var pane: Pane = .general
    private var selection: Binding<Pane?> {
        Binding(get: { pane }, set: { if let value = $0 { pane = value } })
    }

    var body: some View {
        NavigationSplitView {
            List(selection: selection) {
                ForEach(Pane.groups.indices, id: \.self) { index in
                    Section {
                        ForEach(Pane.groups[index]) { pane in
                            Label {
                                Text(pane.title)
                            } icon: {
                                SettingsIcon(symbol: pane.symbol, color: pane.color)
                            }
                            .tag(pane)
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 210, ideal: 215, max: 240)
        } detail: {
            Group {
                switch pane {
                case .general: GeneralPane()
                case .appearance: AppearancePane()
                case .behavior: BehaviorPane()
                case .tabs: TabsPane()
                case .music: MusicPane()
                case .calendar: CalendarPane()
                case .liveActivities: ClosedNotchPane()
                case .shelf: ShelfPane()
                case .tools: ToolsPane()
                case .smartHome: SmartHomeSettings()
                case .ai: AISettings()
                case .plugins: PluginsPane()
                case .permissions: PermissionSettings()
                case .about: AboutPane()
                }
            }
            .navigationTitle(pane.title)
        }
        .frame(width: 780, height: 580)
    }
}

/// The colored rounded square used for icons in System Settings.
struct SettingsIcon: View {
    let symbol: String
    let color: Color

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 22, height: 22)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(color.gradient))
    }
}

/// A caption below a group of settings.
private struct Footnote: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - General

private struct GeneralPane: View {
    @EnvironmentObject var settings: AppSettings
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var language = AppLanguage.current
    @State private var languageChanged = false

    var body: some View {
        Form {
            Section {
                Toggle(L("Launch at login"), isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) {
                        do {
                            if launchAtLogin { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        } catch {
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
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
            }
            Section {
                Picker(L("Shortcut to open the notch"), selection: $settings.hotKey) {
                    ForEach(HotKeyCombo.allCases) { Text($0.title).tag($0) }
                }
            } footer: {
                Footnote(L("From Shortcuts or the terminal: EasyNotch --show <tab>, --hide, --timer <minutes>, --focus."))
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Appearance

private struct AppearancePane: View {
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        Form {
            Section(L("Style")) {
                HStack(spacing: 16) {
                    ForEach(PanelStyle.allCases) { style in
                        StyleCard(style: style, selected: settings.panelStyle == style, tint: settings.glassTint)
                            .onTapGesture { settings.panelStyle = style }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                if settings.panelStyle == .glass {
                    LabeledContent(L("Glass tint")) {
                        HStack {
                            Image(systemName: "sun.max").foregroundStyle(.secondary)
                            Slider(value: $settings.glassTint, in: 0...0.6)
                            Image(systemName: "moon.fill").foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Section {
                Picker(L("Show on"), selection: $settings.displayChoice) {
                    ForEach(DisplayChoice.allCases) { Text($0.title).tag($0) }
                }
                Toggle(L("Without a notch: only show while something happens"), isOn: $settings.hideIdleVirtualNotch)
            } header: {
                Text(L("Display"))
            } footer: {
                Footnote(L("On displays without a notch, EasyNotch draws one in the middle of the menu bar. Built-in display falls back to the main display on Macs without a notch."))
            }
            Section {
                Picker(L("Size of the open notch"), selection: $settings.panelSize) {
                    ForEach(PanelSize.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .onChange(of: settings.panelSize) { old, new in
                    // Start the custom size from the preset that was chosen before
                    if new == .custom, old != .custom {
                        settings.customPanelWidth = old.size.width
                        settings.customPanelHeight = old.size.height
                    }
                }
                if settings.panelSize == .custom {
                    LabeledContent(L("Width")) {
                        HStack {
                            Slider(value: $settings.customPanelWidth, in: PanelSize.widthRange, step: 10)
                            Text("\(Int(settings.customPanelWidth)) pt").monospacedDigit().frame(width: 56, alignment: .trailing)
                        }
                    }
                    LabeledContent(L("Height")) {
                        HStack {
                            Slider(value: $settings.customPanelHeight, in: PanelSize.heightRange, step: 10)
                            Text("\(Int(settings.customPanelHeight)) pt").monospacedDigit().frame(width: 56, alignment: .trailing)
                        }
                    }
                }
                Toggle(L("Resize handle in the open notch"), isOn: $settings.showResizeGrip)
            } footer: {
                Footnote(L("Large shows more of the shelf, clipboard and Smart Home tiles at once. Drag the handle in the bottom-right corner of the open notch to choose any size; double-click it to go back to Standard."))
            }
        }
        .formStyle(.grouped)
    }
}

/// A small picture of the open notch in each style.
private struct StyleCard: View {
    let style: PanelStyle
    let selected: Bool
    let tint: Double

    var body: some View {
        VStack(spacing: 8) {
            ZStack(alignment: .top) {
                LinearGradient(colors: [.blue, .purple, .orange], startPoint: .topLeading, endPoint: .bottomTrailing)
                let shape = UnevenRoundedRectangle(bottomLeadingRadius: 14, bottomTrailingRadius: 14, style: .continuous)
                Group {
                    if style == .glass {
                        Color.clear.glassEffect(.regular.tint(.black.opacity(tint)), in: shape)
                    } else {
                        shape.fill(.black)
                    }
                }
                .frame(width: 150, height: 62)
                .overlay(alignment: .top) {
                    HStack(spacing: 5) {
                        ForEach(0..<4, id: \.self) { _ in Circle().fill(.white.opacity(0.7)).frame(width: 6, height: 6) }
                        Spacer()
                        Capsule().fill(.black).frame(width: 44, height: 12)
                        Spacer()
                        Circle().fill(.white.opacity(0.7)).frame(width: 6, height: 6)
                    }
                    .padding(.horizontal, 12).padding(.top, 2)
                }
                .overlay(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: 6).fill(.white.opacity(0.18))
                        .frame(width: 126, height: 30).padding(.bottom, 8)
                }
            }
            .frame(width: 190, height: 90)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(selected ? Color.accentColor : Color.secondary.opacity(0.25), lineWidth: selected ? 3 : 1))
            Text(style.title).font(.callout.weight(selected ? .semibold : .regular))
        }
        .contentShape(Rectangle())
    }
}

// MARK: - Behavior

private struct BehaviorPane: View {
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        Form {
            Section {
                Picker(L("Open the notch on"), selection: $settings.openMode) {
                    ForEach(OpenMode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                if settings.openMode == .hover {
                    LabeledContent(L("Hover delay")) {
                        Slider(value: $settings.hoverDelay, in: 0...0.8, step: 0.05)
                        Text(String(format: "%.2f s", settings.hoverDelay)).monospacedDigit().frame(width: 52)
                    }
                }
                LabeledContent(L("Close after leaving")) {
                    Slider(value: $settings.collapseDelay, in: 0.1...2, step: 0.1)
                    Text(String(format: "%.1f s", settings.collapseDelay)).monospacedDigit().frame(width: 52)
                }
                Toggle(L("Haptic feedback when opening"), isOn: $settings.hapticsEnabled)
                Toggle(L("Scroll over the closed notch to change the volume"), isOn: $settings.scrollForVolume)
            }
            Section {
                Toggle(L("Reopen the last tab"), isOn: $settings.rememberLastTab)
                Toggle(L("Hide while an app is in full screen"), isOn: $settings.hideInFullscreen)
            } footer: {
                Footnote(L("Dragging files onto the notch always opens the shelf."))
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Tabs

private struct TabsPane: View {
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        Form {
            Section {
                List {
                    ForEach(settings.orderedTabs) { tab in
                        HStack(spacing: 10) {
                            Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary)
                            Image(systemName: tab.symbol).frame(width: 22).foregroundStyle(.secondary)
                            Text(tab.title)
                            Spacer()
                            if tab == .home {
                                Text(L("Always on")).font(.caption).foregroundStyle(.secondary)
                            } else {
                                Toggle("", isOn: Binding(get: { settings.isTabEnabled(tab) },
                                                         set: { settings.setTab(tab, enabled: $0) }))
                                    .labelsHidden().toggleStyle(.switch).controlSize(.small)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .onMove { from, to in
                        var order = settings.orderedTabs
                        order.move(fromOffsets: from, toOffset: to)
                        settings.tabOrder = order.map(\.rawValue)
                    }
                }
                .frame(height: CGFloat(NotchTab.allCases.count) * 34)
                .scrollDisabled(true)
            } header: {
                HStack {
                    Text(L("Drag to reorder"))
                    Spacer()
                    Button(L("Default Order")) { settings.tabOrder = [] }.buttonStyle(.link).font(.caption)
                }
            } footer: {
                Footnote(L("The first five tabs sit left of the camera, the others right of it. Plugins only shows up when the Plugins folder has scripts."))
            }
            HomeLayoutSection()
        }
        .formStyle(.grouped)
    }
}

/// Which modules the Home tab shows, in which order.
private struct HomeLayoutSection: View {
    @EnvironmentObject var settings: AppSettings

    /// Switched-on modules in their order, then the others.
    private var all: [HomeModule] {
        let on = settings.homeModules.compactMap(HomeModule.init(rawValue:))
        return on + HomeModule.allCases.filter { !on.contains($0) }
    }

    var body: some View {
        Section {
            List {
                ForEach(all) { module in
                    HStack(spacing: 10) {
                        Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary)
                        Image(systemName: module.symbol).frame(width: 22).foregroundStyle(.secondary)
                        Text(module.title)
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { settings.homeModules.contains(module.rawValue) },
                            set: { on in
                                var list = all.filter { settings.homeModules.contains($0.rawValue) || ($0 == module && on) }
                                if !on { list.removeAll { $0 == module } }
                                settings.homeModules = list.map(\.rawValue)
                            }))
                            .labelsHidden().toggleStyle(.switch).controlSize(.small)
                    }
                    .padding(.vertical, 2)
                }
                .onMove { from, to in
                    var order = all
                    order.move(fromOffsets: from, toOffset: to)
                    settings.homeModules = order.filter { settings.homeModules.contains($0.rawValue) }.map(\.rawValue)
                }
            }
            .frame(height: CGFloat(HomeModule.allCases.count) * 34)
            .scrollDisabled(true)
            Toggle(L("Lines between modules"), isOn: $settings.homeDividers)
        } header: {
            Text(L("Home tab"))
        } footer: {
            Footnote(L("The music player takes the free space. With a large notch (Appearance) three or four modules fit side by side."))
        }
    }
}

// MARK: - Closed notch

private struct ClosedNotchPane: View {
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        Form {
            Section {
                Toggle(L("Music: cover and equalizer"), isOn: $settings.nowPlayingEnabled)
                Toggle(L("Lyrics"), isOn: $settings.lyricsInClosedNotch).disabled(!settings.lyricsEnabled)
                Toggle(L("Next event"), isOn: $settings.nextEventInNotch).disabled(!settings.calendarEnabled)
                Toggle(L("Download progress"), isOn: $settings.downloadsEnabled)
                Toggle(L("Live captions"), isOn: $settings.captionsInNotch)
            } header: {
                Text(L("Next to the camera"))
            } footer: {
                Footnote(L("Timers, focus blocks, recordings and dictation always show while they run."))
            }
            Section(L("Short hints")) {
                Toggle(L("Volume and brightness display"), isOn: $settings.hudEnabled)
                Toggle(L("Battery and charging"), isOn: $settings.batteryEnabled)
                Toggle(L("Microphone, camera, AirPods and Focus"), isOn: $settings.liveHintsEnabled)
            }
            Section {
                Toggle(L("Notifications in the notch (experimental)"), isOn: $settings.notificationsEnabled)
            } footer: {
                Footnote(L("Shows banners from WhatsApp, Messages and other apps in the notch and lets you reply while the banner is still on screen. Reads the banners through Accessibility; nothing leaves your Mac."))
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Music

private struct MusicPane: View {
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        Form {
            Section {
                Toggle(L("Now Playing"), isOn: $settings.nowPlayingEnabled)
                Toggle(L("Lyrics"), isOn: $settings.lyricsEnabled)
                Toggle(L("Lyrics in the closed notch"), isOn: $settings.lyricsInClosedNotch)
                    .disabled(!settings.lyricsEnabled)
            } footer: {
                Footnote(L("Works with Apple Music, Spotify, browsers and every other app that reports what's playing. Lyrics come from LRCLIB."))
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Calendar & weather

private struct CalendarPane: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var calendar: CalendarService
    @EnvironmentObject var weather: WeatherService

    var body: some View {
        Form {
            Section {
                Toggle(L("Calendar"), isOn: $settings.calendarEnabled)
                Toggle(L("Reminders"), isOn: $settings.remindersEnabled)
                Toggle(L("Next event in the closed notch"), isOn: $settings.nextEventInNotch)
                    .disabled(!settings.calendarEnabled)
                if settings.calendarEnabled && settings.nextEventInNotch {
                    Stepper(LF("Show %d minutes before", settings.nextEventLeadMinutes),
                            value: $settings.nextEventLeadMinutes, in: 1...60)
                }
            }
            if settings.calendarEnabled && !calendar.eventCalendars.isEmpty {
                CalendarPicker(title: L("Calendars"), sources: calendar.eventCalendars)
            }
            if settings.remindersEnabled && !calendar.reminderLists.isEmpty {
                CalendarPicker(title: L("Reminder lists"), sources: calendar.reminderLists)
            }
            Section {
                Picker(L("Calendar with due dates"), selection: $settings.deadlinesCalendar) {
                    Text(L("None")).tag("")
                    ForEach(calendar.eventCalendars) { source in
                        Text(source.account.isEmpty ? source.title : "\(source.title) (\(source.account))").tag(source.id)
                    }
                }
            } header: {
                Text(L("Deadlines"))
            } footer: {
                Footnote(L("Shown with a countdown in the Deadlines module of the Home tab. For Moodle: Calendar → Export calendar → copy the URL, then in the Calendar app choose File → New Calendar Subscription."))
            }
            Section(L("Weather")) {
                TextField(L("City"), text: $settings.weatherCity, prompt: Text("Darmstadt"))
                    .onSubmit { weather.refresh() }
                if let current = weather.weather {
                    LabeledContent(current.place, value: "\(Int(current.temperature.rounded()))°")
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Shelf & clipboard

private struct ShelfPane: View {
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        Form {
            Section(L("File shelf")) {
                Toggle(L("File shelf"), isOn: $settings.shelfEnabled)
                Toggle(L("Put new screenshots on the shelf"), isOn: $settings.screenshotsToShelf)
                    .disabled(!settings.shelfEnabled)
            }
            Section {
                Toggle(L("Clipboard history"), isOn: $settings.clipboardEnabled)
                Stepper(LF("Keep %d items", settings.clipboardLimit), value: $settings.clipboardLimit, in: 10...200, step: 10)
                    .disabled(!settings.clipboardEnabled)
                Toggle(L("Skip passwords and API keys"), isOn: $settings.clipboardSkipSecrets)
                    .disabled(!settings.clipboardEnabled)
            } header: {
                Text(L("Clipboard"))
            } footer: {
                Footnote(L("Copies from password managers are never stored. With the option above, text that looks like a token or key is skipped too."))
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Tools

private struct ToolsPane: View {
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        Form {
            Section {
                Toggle(L("Tools tab"), isOn: $settings.toolsEnabled)
            }
            Section(L("Focus timer")) {
                Stepper(LF("Focus: %d min", settings.focusWorkMinutes), value: $settings.focusWorkMinutes, in: 5...120, step: 5)
                Stepper(LF("Short break: %d min", settings.focusShortBreakMinutes), value: $settings.focusShortBreakMinutes, in: 1...30)
                Stepper(LF("Long break: %d min", settings.focusLongBreakMinutes), value: $settings.focusLongBreakMinutes, in: 5...60, step: 5)
                Stepper(LF("Long break after %d focus blocks", settings.focusSessionsBeforeLongBreak),
                        value: $settings.focusSessionsBeforeLongBreak, in: 2...8)
                Toggle(L("Start the next block automatically"), isOn: $settings.focusAutoContinue)
            }
            Section {
                SubjectsEditor(subjects: $settings.focusSubjects)
            } header: {
                Text(L("Subjects"))
            } footer: {
                Footnote(L("Pick a subject before a focus block; the Tools tab shows this week's time per subject."))
            }
            Section {
                TextField(L("When focus starts"), text: $settings.focusShortcutOn, prompt: Text(L("Name of a shortcut")))
                TextField(L("When focus ends"), text: $settings.focusShortcutOff, prompt: Text(L("Name of a shortcut")))
            } header: {
                Text(L("Run a shortcut"))
            } footer: {
                Footnote(L("Optional: Shortcuts to run, e.g. one that turns on a Focus mode with “Set Focus”."))
            }
            Section {
                Picker(L("Language"), selection: $settings.transcriptionLanguage) {
                    Text(L("System")).tag("")
                    Text("Deutsch").tag("de-DE")
                    Text("English (US)").tag("en-US")
                    Text("English (UK)").tag("en-GB")
                }
                Toggle(L("Show captions below the notch"), isOn: $settings.captionsInNotch)
                LabeledContent(L("Lecture recordings")) {
                    Button(L("Open Folder")) { NSWorkspace.shared.open(TranscriptionService.folder) }
                }
                LabeledContent(L("Screen recordings")) {
                    Button(L("Open Folder")) { NSWorkspace.shared.open(ScreenRecorder.folder) }
                }
            } header: {
                Text(L("Captions and lectures"))
            } footer: {
                Footnote(L("Lectures are saved with transcript in Documents → EasyNotch Recordings."))
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Plugins

private struct PluginsPane: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var plugins: PluginService

    var body: some View {
        Form {
            Section {
                Toggle(L("Plugins"), isOn: $settings.pluginsEnabled)
                HStack {
                    Button(L("Open Plugins Folder")) { NSWorkspace.shared.open(PluginService.folder) }
                    Button(L("Add Example")) { plugins.createExample() }
                    Spacer()
                    Button(L("Reload")) { plugins.reload() }
                }
            } footer: {
                Footnote(L("Every executable script in the Plugins folder becomes a card in its own tab. It prints JSON with text, values, progress bars, buttons and toggles, or plain text. The refresh interval can be part of the name, e.g. weather.5m.sh."))
            }
            if !plugins.plugins.isEmpty {
                Section(L("Installed")) {
                    ForEach(plugins.plugins) { plugin in
                        HStack {
                            Image(systemName: plugin.symbol).foregroundStyle(.secondary).frame(width: 20)
                            VStack(alignment: .leading) {
                                Text(plugin.title)
                                Text(plugin.url.lastPathComponent).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if plugin.error != nil {
                                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                                    .help(plugin.error ?? "")
                            }
                            Button { NSWorkspace.shared.activateFileViewerSelecting([plugin.url]) } label: {
                                Image(systemName: "magnifyingglass")
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - About

private struct AboutPane: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var updater: Updater
    @State private var confirmReset = false

    var body: some View {
        Form {
            Section {
                VStack(spacing: 8) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96)
                    Text("EasyNotch").font(.title2.weight(.semibold))
                    Text(LF("Version %@", Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""))
                        .foregroundStyle(.secondary)
                    HStack {
                        Button(L("GitHub")) { NSWorkspace.shared.open(URL(string: "https://github.com/lucal2211/EasyNotch")!) }
                        Button(L("Releases")) { NSWorkspace.shared.open(URL(string: "https://github.com/lucal2211/EasyNotch/releases")!) }
                    }
                    .padding(.top, 4)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
            }
            Section {
                Toggle(L("Check for updates automatically"), isOn: $settings.checkForUpdates)
                LabeledContent(L("Updates")) {
                    HStack {
                        updateStatus
                        Button(L("Check now")) { updater.check() }
                            .disabled(updater.phase == .checking || updater.phase == .downloading)
                    }
                }
                if let release = updater.release, updater.phase == .available || updater.phase.isFailure {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(LF("EasyNotch %@ is available.", release.version)).font(.headline)
                        if !release.notes.isEmpty {
                            ScrollView {
                                Text(release.notes).font(.caption).frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .frame(maxHeight: 110)
                        }
                        HStack {
                            if updater.canInstall {
                                Button(L("Install and Relaunch")) { updater.install() }.buttonStyle(.borderedProminent)
                            } else {
                                Text(L("This is a local build; update it with Scripts/install-dev.sh."))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Button(L("Release Notes")) { NSWorkspace.shared.open(release.page) }
                        }
                    }
                    .padding(.vertical, 4)
                }
            } header: {
                Text(L("Updates"))
            }
            Section {
                LabeledContent(L("Reset all settings")) {
                    Button(L("Reset…"), role: .destructive) { confirmReset = true }
                }
                LabeledContent(L("Quit EasyNotch")) {
                    Button(L("Quit")) { NSApp.terminate(nil) }
                }
            }
        }
        .formStyle(.grouped)
        .alert(L("Reset all settings?"), isPresented: $confirmReset) {
            Button(L("Reset"), role: .destructive) { settings.resetAll() }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text(L("EasyNotch restarts with its default settings. Shelf, notes, API keys and tokens are kept."))
        }
    }
}

private extension AboutPane {
    @ViewBuilder var updateStatus: some View {
        switch updater.phase {
        case .idle: EmptyView()
        case .checking: ProgressView().controlSize(.small)
        case .upToDate: Text(L("Up to date")).foregroundStyle(.secondary)
        case .available: Text(L("Update available")).foregroundStyle(.green)
        case .downloading: HStack { ProgressView().controlSize(.small); Text(L("Downloading …")) }
        case .installing: Text(L("Installing …"))
        case .failed(let message): Text(message).foregroundStyle(.red).lineLimit(2)
        }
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

            Section {
                Toggle(L("Coding agents tab"), isOn: $settings.agentsEnabled)
                Toggle(L("AI chat tab"), isOn: $settings.chatEnabled)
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
    @State private var screen = Permissions.hasScreenRecording
    @State private var microphone = AVCaptureDevice.authorizationStatus(for: .audio)
    @State private var fullDisk = Permissions.hasFullDiskAccess
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            Section(L("Needed")) {
                row("accessibility", .blue, L("Accessibility"),
                    L("Volume and brightness display, notifications."), granted: accessibility) {
                    Permissions.requestAccessibility()
                    Permissions.openAccessibilitySettings()
                }
                row("calendar", .red, L("Calendar & Reminders"), L("Your next events and open reminders."),
                    granted: calendar.status == .fullAccess) {
                    if calendar.status == .notDetermined { calendar.requestAccess() } else { Permissions.openCalendarSettings() }
                }
            }
            Section(L("Only for some tools")) {
                row("rectangle.dashed.badge.record", .purple, L("Screen Recording"),
                    L("Screen recordings and copying text from the screen."), granted: screen) {
                    Permissions.requestScreenRecording()
                }
                row("mic.fill", .orange, L("Microphone"), L("Dictation, captions and lectures from the microphone."),
                    granted: microphone == .authorized) {
                    if microphone == .notDetermined {
                        AVCaptureDevice.requestAccess(for: .audio) { _ in }
                    } else {
                        Permissions.openMicrophoneSettings()
                    }
                }
                row("speaker.wave.2.fill", .pink, L("System Audio Recording"),
                    L("Volume per app, captions and lectures from Mac audio. macOS asks the first time you use them."),
                    granted: nil) {
                    Permissions.openAudioCaptureSettings()
                }
                row("internaldrive.fill", .gray, L("Full Disk Access"), L("Shows your Focus mode in the notch."),
                    granted: fullDisk) {
                    Permissions.openFullDiskAccessSettings()
                }
            }
            Section {
                Footnote(L("EasyNotch is not signed by Apple. After installing a new version, remove EasyNotch under Accessibility and add it again."))
            }
        }
        .formStyle(.grouped)
        .onReceive(timer) { _ in
            accessibility = Permissions.hasAccessibility
            screen = Permissions.hasScreenRecording
            microphone = AVCaptureDevice.authorizationStatus(for: .audio)
            fullDisk = Permissions.hasFullDiskAccess
        }
    }

    /// `granted == nil` means macOS offers no way to check.
    private func row(_ symbol: String, _ color: Color, _ title: String, _ detail: String,
                     granted: Bool?, action: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            SettingsIcon(symbol: symbol, color: color)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if granted == true {
                Label(L("Allowed"), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
                Button(granted == nil ? L("Open Settings") : L("Allow…"), action: action)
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
            Section {
                Toggle(L("Smart Home tab"), isOn: $settings.smartEnabled)
            }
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

            Section {
                TextEditor(text: $settings.homeAssistantAlerts)
                    .font(.system(size: 12, design: .monospaced))
                    .frame(height: 54)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))
            } header: {
                Text(L("Camera alerts"))
            } footer: {
                Footnote(L("One line per sensor: binary_sensor.garage_motion > camera.garage. When the sensor turns on (or a doorbell event fires), the camera picture pops out of the notch."))
            }

            HomeKitAddonSection()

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

/// Simple list editor for focus subjects.
private struct SubjectsEditor: View {
    @Binding var subjects: [String]
    @State private var draft = ""

    var body: some View {
        ForEach(subjects, id: \.self) { subject in
            HStack {
                Text(subject)
                Spacer()
                Button(role: .destructive) { subjects.removeAll { $0 == subject } } label: { Image(systemName: "minus.circle") }
                    .buttonStyle(.borderless)
            }
        }
        HStack {
            TextField(L("New subject"), text: $draft, prompt: Text(L("e.g. Mechanics")))
                .onSubmit(add)
            Button(L("Add"), action: add).disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    private func add() {
        let name = draft.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !subjects.contains(name) else { return }
        subjects.append(name)
        draft = ""
    }
}

/// Status of the EasyNotch Home add-on (native HomeKit) and which accessories to show.
private struct HomeKitAddonSection: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var homeKit: HomeKitService
    @State private var installed = AddonManager.isInstalled(.homeKit)

    var body: some View {
        Section {
            if installed {
                LabeledContent(L("Status"), value: statusText)
                Toggle(L("Show sensor alerts in the notch"), isOn: $settings.homeKitAlerts)
                if let home = homeKit.home {
                    ForEach(home.accessories) { accessory in
                        Toggle(isOn: favoriteBinding(accessory.id)) {
                            Text(accessory.room.isEmpty ? accessory.name : "\(accessory.name) · \(accessory.room)")
                        }
                    }
                }
                HStack {
                    Button(L("Restart add-on")) {
                        AddonManager.quit(.homeKit)
                        homeKit.stop()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { homeKit.start() }
                    }
                    Button(L("Remove add-on"), role: .destructive) {
                        homeKit.stop()
                        AddonManager.uninstall(.homeKit)
                        installed = false
                    }
                }
            } else {
                Text(L("EasyNotch Home is an optional add-on that shows every HomeKit accessory live, with brightness and blind sliders, scenes and sensor alerts."))
                Text(L("Apple only grants HomeKit access on the Mac to apps signed for registered Macs with a paid developer account, so it can't be downloaded here. If you have such an account, build it from Addons/HomeKitHelper in the source code; EasyNotch picks it up automatically."))
                    .foregroundStyle(.secondary)
                HStack {
                    Button(L("Open Add-ons Folder")) { AddonManager.revealFolder() }
                    Button(L("Instructions")) {
                        NSWorkspace.shared.open(URL(string: "https://github.com/lucal2211/EasyNotch/tree/main/Addons/HomeKitHelper")!)
                    }
                    Button(L("Check again")) {
                        installed = AddonManager.isInstalled(.homeKit)
                        if installed { homeKit.start() }
                    }
                }
            }
        } header: {
            Text(L("HomeKit add-on"))
        } footer: {
            if installed {
                Footnote(L("Switch accessories on to show only those; with none switched on, all are shown."))
            }
        }
        .onAppear { if installed { homeKit.start() } }
    }

    private var statusText: String {
        switch homeKit.state {
        case .connected: return LF("Connected · %d accessories", homeKit.home?.accessories.count ?? 0)
        case .starting: return L("Starting …")
        case .needsPermission: return L("No access to Home (System Settings → Privacy & Security → Home)")
        case .failed(let message): return message
        case .notInstalled: return L("Not installed")
        }
    }

    private func favoriteBinding(_ id: String) -> Binding<Bool> {
        Binding(get: { settings.homeKitFavorites.contains(id) },
                set: { on in
                    if on { settings.homeKitFavorites.append(id) } else { settings.homeKitFavorites.removeAll { $0 == id } }
                })
    }
}
