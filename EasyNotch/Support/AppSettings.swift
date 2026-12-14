import Foundation
import Combine

/// Look of the expanded notch.
enum PanelStyle: String, CaseIterable, Identifiable {
    case black, glass
    var id: String { rawValue }
    var title: String { self == .black ? L("Black") : L("Liquid Glass") }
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

    /// Calendars and reminder lists the user switched off. Stored as exclusions so new calendars show up by default.
    @Published var hiddenCalendars: Set<String> { didSet { save(Array(hiddenCalendars), "hiddenCalendars") } }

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
    }

    private func save(_ value: Any, _ key: String) {
        defaults.set(value, forKey: key)
    }
}
