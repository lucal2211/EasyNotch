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
    }

    private func save(_ value: Any, _ key: String) {
        defaults.set(value, forKey: key)
    }
}
