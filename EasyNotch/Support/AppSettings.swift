import Foundation
import Combine

/// Look of the expanded notch.
enum PanelStyle: String, CaseIterable, Identifiable {
    case black, glass
    var id: String { rawValue }
    var title: String { self == .black ? L("Black") : L("Liquid Glass") }
}

enum PanelSize: String, CaseIterable, Identifiable {
    case compact, standard, large, custom
    var id: String { rawValue }
    var title: String {
        switch self {
        case .compact: return L("Compact")
        case .standard: return L("Standard")
        case .large: return L("Large")
        case .custom: return L("Custom")
        }
    }
    var size: CGSize {
        switch self {
        case .compact: return CGSize(width: 640, height: 240)
        case .standard: return CGSize(width: 700, height: 262)
        case .large: return CGSize(width: 770, height: 300)
        case .custom:
            let settings = AppSettings.shared
            return Self.clamp(CGSize(width: settings.customPanelWidth, height: settings.customPanelHeight))
        }
    }

    /// Limits for the custom size: below this the tabs don't fit, above it the panel covers too much.
    static let widthRange: ClosedRange<Double> = 560...1200
    static let heightRange: ClosedRange<Double> = 200...480

    static func clamp(_ size: CGSize) -> CGSize {
        CGSize(width: min(max(size.width, widthRange.lowerBound), widthRange.upperBound).rounded(),
               height: min(max(size.height, heightRange.lowerBound), heightRange.upperBound).rounded())
    }
}

enum DisplayChoice: String, CaseIterable, Identifiable {
    case builtIn, main, mouse
    var id: String { rawValue }
    var title: String {
        switch self {
        case .builtIn: return L("Built-in display")
        case .main: return L("Main display")
        case .mouse: return L("Display with the pointer")
        }
    }
}

enum OpenMode: String, CaseIterable, Identifiable {
    case hover, click
    var id: String { rawValue }
    var title: String { self == .hover ? L("Hover") : L("Click") }
}

/// All user settings, persisted in UserDefaults.
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    private let defaults = UserDefaults.standard

    // Features
    @Published var nowPlayingEnabled: Bool { didSet { save(nowPlayingEnabled, "nowPlayingEnabled") } }
    @Published var shelfEnabled: Bool { didSet { save(shelfEnabled, "shelfEnabled") } }
    @Published var clipboardEnabled: Bool { didSet { save(clipboardEnabled, "clipboardEnabled") } }
    @Published var hudEnabled: Bool { didSet { save(hudEnabled, "hudEnabled") } }
    @Published var calendarEnabled: Bool { didSet { save(calendarEnabled, "calendarEnabled") } }
    @Published var batteryEnabled: Bool { didSet { save(batteryEnabled, "batteryEnabled") } }
    @Published var notificationsEnabled: Bool { didSet { save(notificationsEnabled, "notificationsEnabled") } }
    @Published var agentsEnabled: Bool { didSet { save(agentsEnabled, "agentsEnabled") } }
    @Published var chatEnabled: Bool { didSet { save(chatEnabled, "chatEnabled") } }

    // Behaviour
    @Published var hoverDelay: Double { didSet { save(hoverDelay, "hoverDelay") } }
    @Published var hapticsEnabled: Bool { didSet { save(hapticsEnabled, "hapticsEnabled") } }
    @Published var clipboardLimit: Int { didSet { save(clipboardLimit, "clipboardLimit") } }
    @Published var panelStyle: PanelStyle { didSet { save(panelStyle.rawValue, "panelStyle") } }

    // AI chat
    @Published var chatModel: String { didSet { save(chatModel, "chatModel") } }

    // 0.2
    @Published var toolsEnabled: Bool { didSet { save(toolsEnabled, "toolsEnabled") } }
    @Published var smartEnabled: Bool { didSet { save(smartEnabled, "smartEnabled") } }
    @Published var remindersEnabled: Bool { didSet { save(remindersEnabled, "remindersEnabled") } }
    @Published var lyricsEnabled: Bool { didSet { save(lyricsEnabled, "lyricsEnabled") } }
    @Published var lyricsInClosedNotch: Bool { didSet { save(lyricsInClosedNotch, "lyricsInClosedNotch") } }
    @Published var liveHintsEnabled: Bool { didSet { save(liveHintsEnabled, "liveHintsEnabled") } }
    @Published var approvalsEnabled: Bool { didSet { save(approvalsEnabled, "approvalsEnabled") } }
    @Published var weatherCity: String { didSet { save(weatherCity, "weatherCity") } }
    @Published var hotKey: HotKeyCombo { didSet { save(hotKey.rawValue, "hotKey") } }
    @Published var homeAssistantURL: String { didSet { save(homeAssistantURL, "homeAssistantURL") } }
    @Published var homeAssistantEntities: String { didSet { save(homeAssistantEntities, "homeAssistantEntities") } }
    // 0.3
    @Published var focusWorkMinutes: Int { didSet { save(focusWorkMinutes, "focusWorkMinutes") } }
    @Published var focusShortBreakMinutes: Int { didSet { save(focusShortBreakMinutes, "focusShortBreakMinutes") } }
    @Published var focusLongBreakMinutes: Int { didSet { save(focusLongBreakMinutes, "focusLongBreakMinutes") } }
    @Published var focusSessionsBeforeLongBreak: Int { didSet { save(focusSessionsBeforeLongBreak, "focusSessionsBeforeLongBreak") } }
    @Published var focusAutoContinue: Bool { didSet { save(focusAutoContinue, "focusAutoContinue") } }
    @Published var focusShortcutOn: String { didSet { save(focusShortcutOn, "focusShortcutOn") } }
    @Published var focusShortcutOff: String { didSet { save(focusShortcutOff, "focusShortcutOff") } }
    @Published var nextEventInNotch: Bool { didSet { save(nextEventInNotch, "nextEventInNotch") } }
    @Published var nextEventLeadMinutes: Int { didSet { save(nextEventLeadMinutes, "nextEventLeadMinutes") } }
    @Published var clipboardSkipSecrets: Bool { didSet { save(clipboardSkipSecrets, "clipboardSkipSecrets") } }
    @Published var downloadsEnabled: Bool { didSet { save(downloadsEnabled, "downloadsEnabled") } }
    @Published var screenRecordMicrophone: Bool { didSet { save(screenRecordMicrophone, "screenRecordMicrophone") } }
    @Published var transcriptionLanguage: String { didSet { save(transcriptionLanguage, "transcriptionLanguage") } }
    @Published var captionsInNotch: Bool { didSet { save(captionsInNotch, "captionsInNotch") } }
    @Published var pluginsEnabled: Bool { didSet { save(pluginsEnabled, "pluginsEnabled") } }

    // Settings overhaul
    @Published var glassTint: Double { didSet { save(glassTint, "glassTint") } }
    @Published var panelSize: PanelSize { didSet { save(panelSize.rawValue, "panelSize") } }
    @Published var customPanelWidth: Double { didSet { save(customPanelWidth, "customPanelWidth") } }
    @Published var customPanelHeight: Double { didSet { save(customPanelHeight, "customPanelHeight") } }
    @Published var showResizeGrip: Bool { didSet { save(showResizeGrip, "showResizeGrip") } }
    /// Widths of Home modules set by dragging the handle between them.
    @Published var homeModuleWidths: [String: Double] { didSet { save(homeModuleWidths, "homeModuleWidths") } }
    @Published var openMode: OpenMode { didSet { save(openMode.rawValue, "openMode") } }
    @Published var collapseDelay: Double { didSet { save(collapseDelay, "collapseDelay") } }
    @Published var hideInFullscreen: Bool { didSet { save(hideInFullscreen, "hideInFullscreen") } }
    @Published var rememberLastTab: Bool { didSet { save(rememberLastTab, "rememberLastTab") } }
    @Published var displayChoice: DisplayChoice { didSet { save(displayChoice.rawValue, "displayChoice") } }
    /// On displays without a notch, only show the black pill while something happens.
    @Published var hideIdleVirtualNotch: Bool { didSet { save(hideIdleVirtualNotch, "hideIdleVirtualNotch") } }
    @Published var scrollForVolume: Bool { didSet { save(scrollForVolume, "scrollForVolume") } }
    @Published var screenshotsToShelf: Bool { didSet { save(screenshotsToShelf, "screenshotsToShelf") } }
    /// Modules of the Home tab, in order (raw values of HomeModule).
    @Published var homeModules: [String] { didSet { save(homeModules, "homeModules") } }
    @Published var homeDividers: Bool { didSet { save(homeDividers, "homeDividers") } }
    /// Tab order as raw values; tabs missing here keep their default position at the end.
    @Published var tabOrder: [String] { didSet { save(tabOrder, "tabOrder") } }

    /// Calendars and reminder lists the user switched off. Stored as exclusions so new calendars show up by default.
    @Published var hiddenCalendars: Set<String> { didSet { save(Array(hiddenCalendars), "hiddenCalendars") } }

    // 0.5
    /// Lines like "binary_sensor.garage_motion > camera.garage": a sensor that pops up a camera picture.
    @Published var homeAssistantAlerts: String { didSet { save(homeAssistantAlerts, "homeAssistantAlerts") } }
    /// HomeKit accessories shown in Smart Home (empty = all).
    @Published var homeKitFavorites: [String] { didSet { save(homeKitFavorites, "homeKitFavorites") } }
    @Published var homeKitAlerts: Bool { didSet { save(homeKitAlerts, "homeKitAlerts") } }
    /// Calendar with due dates (e.g. a subscribed Moodle calendar) for the Deadlines module.
    @Published var deadlinesCalendar: String { didSet { save(deadlinesCalendar, "deadlinesCalendar") } }
    @Published var focusSubjects: [String] { didSet { save(focusSubjects, "focusSubjects") } }
    @Published var checkForUpdates: Bool { didSet { save(checkForUpdates, "checkForUpdates") } }

    private init() {
        func bool(_ key: String, _ fallback: Bool) -> Bool {
            UserDefaults.standard.object(forKey: key) as? Bool ?? fallback
        }
        nowPlayingEnabled = bool("nowPlayingEnabled", true)
        shelfEnabled = bool("shelfEnabled", true)
        clipboardEnabled = bool("clipboardEnabled", true)
        hudEnabled = bool("hudEnabled", true)
        calendarEnabled = bool("calendarEnabled", true)
        batteryEnabled = bool("batteryEnabled", true)
        notificationsEnabled = bool("notificationsEnabled", false)
        agentsEnabled = bool("agentsEnabled", true)
        chatEnabled = bool("chatEnabled", true)

        hoverDelay = UserDefaults.standard.object(forKey: "hoverDelay") as? Double ?? 0.15
        hapticsEnabled = bool("hapticsEnabled", true)
        clipboardLimit = UserDefaults.standard.object(forKey: "clipboardLimit") as? Int ?? 30
        panelStyle = PanelStyle(rawValue: UserDefaults.standard.string(forKey: "panelStyle") ?? "") ?? .glass
        chatModel = UserDefaults.standard.string(forKey: "chatModel") ?? "claude-sonnet-5-5"

        let defaults = UserDefaults.standard
        toolsEnabled = bool("toolsEnabled", true)
        smartEnabled = bool("smartEnabled", true)
        remindersEnabled = bool("remindersEnabled", true)
        lyricsEnabled = bool("lyricsEnabled", true)
        lyricsInClosedNotch = bool("lyricsInClosedNotch", false)
        liveHintsEnabled = bool("liveHintsEnabled", true)
        approvalsEnabled = bool("approvalsEnabled", true)
        weatherCity = defaults.string(forKey: "weatherCity") ?? ""
        hotKey = HotKeyCombo(rawValue: defaults.string(forKey: "hotKey") ?? "") ?? .controlOptionSpace
        homeAssistantURL = defaults.string(forKey: "homeAssistantURL") ?? ""
        homeAssistantEntities = defaults.string(forKey: "homeAssistantEntities") ?? ""
        hiddenCalendars = Set(defaults.stringArray(forKey: "hiddenCalendars") ?? [])
        glassTint = defaults.object(forKey: "glassTint") as? Double ?? 0.18
        panelSize = PanelSize(rawValue: defaults.string(forKey: "panelSize") ?? "") ?? .standard
        customPanelWidth = defaults.object(forKey: "customPanelWidth") as? Double ?? 700
        customPanelHeight = defaults.object(forKey: "customPanelHeight") as? Double ?? 262
        showResizeGrip = bool("showResizeGrip", true)
        homeModuleWidths = defaults.dictionary(forKey: "homeModuleWidths") as? [String: Double] ?? [:]
        openMode = OpenMode(rawValue: defaults.string(forKey: "openMode") ?? "") ?? .hover
        collapseDelay = defaults.object(forKey: "collapseDelay") as? Double ?? 0.3
        hideInFullscreen = defaults.object(forKey: "hideInFullscreen") as? Bool ?? true
        rememberLastTab = defaults.object(forKey: "rememberLastTab") as? Bool ?? true
        tabOrder = defaults.stringArray(forKey: "tabOrder") ?? []
        homeModules = defaults.stringArray(forKey: "homeModules") ?? ["music", "calendar"]
        homeDividers = defaults.object(forKey: "homeDividers") as? Bool ?? false
        scrollForVolume = defaults.object(forKey: "scrollForVolume") as? Bool ?? true
        screenshotsToShelf = defaults.object(forKey: "screenshotsToShelf") as? Bool ?? true
        displayChoice = DisplayChoice(rawValue: defaults.string(forKey: "displayChoice") ?? "") ?? .builtIn
        hideIdleVirtualNotch = defaults.object(forKey: "hideIdleVirtualNotch") as? Bool ?? false

        func int(_ key: String, _ fallback: Int) -> Int { defaults.object(forKey: key) as? Int ?? fallback }
        focusWorkMinutes = int("focusWorkMinutes", 25)
        focusShortBreakMinutes = int("focusShortBreakMinutes", 5)
        focusLongBreakMinutes = int("focusLongBreakMinutes", 15)
        focusSessionsBeforeLongBreak = int("focusSessionsBeforeLongBreak", 4)
        focusAutoContinue = bool("focusAutoContinue", true)
        focusShortcutOn = defaults.string(forKey: "focusShortcutOn") ?? ""
        focusShortcutOff = defaults.string(forKey: "focusShortcutOff") ?? ""
        nextEventInNotch = bool("nextEventInNotch", true)
        nextEventLeadMinutes = int("nextEventLeadMinutes", 10)
        clipboardSkipSecrets = bool("clipboardSkipSecrets", true)
        downloadsEnabled = bool("downloadsEnabled", true)
        screenRecordMicrophone = bool("screenRecordMicrophone", false)
        transcriptionLanguage = defaults.string(forKey: "transcriptionLanguage") ?? ""
        captionsInNotch = bool("captionsInNotch", true)
        pluginsEnabled = bool("pluginsEnabled", true)
        homeAssistantAlerts = defaults.string(forKey: "homeAssistantAlerts") ?? ""
        homeKitFavorites = defaults.stringArray(forKey: "homeKitFavorites") ?? []
        homeKitAlerts = bool("homeKitAlerts", true)
        deadlinesCalendar = defaults.string(forKey: "deadlinesCalendar") ?? ""
        focusSubjects = defaults.stringArray(forKey: "focusSubjects") ?? []
        checkForUpdates = bool("checkForUpdates", true)
    }

    private func save(_ value: Any, _ key: String) {
        defaults.set(value, forKey: key)
    }
}

extension AppSettings {
    /// All tabs in the user's order.
    var orderedTabs: [NotchTab] {
        let saved = tabOrder.compactMap(NotchTab.init(rawValue:))
        return saved + NotchTab.allCases.filter { !saved.contains($0) }
    }

    func isTabEnabled(_ tab: NotchTab) -> Bool {
        switch tab {
        case .home: return true
        case .shelf: return shelfEnabled
        case .clipboard: return clipboardEnabled
        case .tools: return toolsEnabled
        case .smart: return smartEnabled
        case .plugins: return pluginsEnabled
        case .agents: return agentsEnabled
        case .chat: return chatEnabled
        }
    }

    func setTab(_ tab: NotchTab, enabled: Bool) {
        switch tab {
        case .home: break
        case .shelf: shelfEnabled = enabled
        case .clipboard: clipboardEnabled = enabled
        case .tools: toolsEnabled = enabled
        case .smart: smartEnabled = enabled
        case .plugins: pluginsEnabled = enabled
        case .agents: agentsEnabled = enabled
        case .chat: chatEnabled = enabled
        }
    }

    /// Restores every setting to its default.
    func resetAll() {
        if let domain = Bundle.main.bundleIdentifier { UserDefaults.standard.removePersistentDomain(forName: domain) }
        AppDelegate.relaunch()
    }
}
