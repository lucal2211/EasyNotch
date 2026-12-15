import EventKit
import AppKit
import Combine

/// Upcoming events from the macOS Calendar (includes Google/Exchange accounts added in System Settings).
final class CalendarService: ObservableObject {
    struct Event: Identifiable, Equatable {
        let id: String
        let title: String
        let start: Date
        let end: Date
        let isAllDay: Bool
        let color: NSColor
        var location: String? = nil
        /// Zoom, Meet, Teams or Webex link found in the event.
        var meetingURL: URL? = nil
    }

    private static let meetingPattern = try? NSRegularExpression(
        pattern: #"https://([a-z0-9-]+\.)?(zoom\.us/(j|my|w)/|meet\.google\.com/|teams\.microsoft\.com/l/meetup-join/|teams\.live\.com/meet/|[a-z0-9-]+\.webex\.com/)[^\s<>"]*"#,
        options: [.caseInsensitive])

    /// The first video call link in the event's URL, location or notes.
    static func meetingLink(in event: EKEvent) -> URL? {
        let text = [event.url?.absoluteString, event.location, event.notes].compactMap { $0 }.joined(separator: "\n")
        let range = NSRange(text.startIndex..., in: text)
        guard let match = meetingPattern?.firstMatch(in: text, range: range),
              let swiftRange = Range(match.range, in: text) else { return nil }
        return URL(string: String(text[swiftRange]))
    }

    struct Reminder: Identifiable, Equatable {
        let id: String
        let title: String
        let due: Date?
        let color: NSColor
    }

    /// A calendar or reminder list the user can switch on or off in Settings.
    struct Source: Identifiable, Equatable {
        let id: String
        let title: String
        let account: String
        let color: NSColor
    }

    @Published private(set) var eventCalendars: [Source] = []
    @Published private(set) var reminderLists: [Source] = []
    @Published private(set) var events: [Event] = []
    @Published private(set) var status = EKEventStore.authorizationStatus(for: .event)
    @Published private(set) var reminders: [Reminder] = []
    @Published private(set) var reminderStatus = EKEventStore.authorizationStatus(for: .reminder)

    private let store = EKEventStore()
    private var timer: Timer?
    private var settingsObserver: AnyCancellable?

    init() {
        // Reload as soon as a calendar is switched on or off in Settings
        settingsObserver = AppSettings.shared.$hiddenCalendars
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.load(); self?.loadReminders() }
            }
    }

    private func sources(for type: EKEntityType) -> [Source] {
        store.calendars(for: type)
            .map { Source(id: $0.calendarIdentifier, title: $0.title,
                          account: $0.source?.title ?? "", color: $0.color ?? .systemBlue) }
            .sorted { ($0.account, $0.title) < ($1.account, $1.title) }
    }

    /// Calendars of the given type that are switched on; nil when none are hidden (means all).
    private func enabledCalendars(for type: EKEntityType) -> [EKCalendar]? {
        let hidden = AppSettings.shared.hiddenCalendars
        let all = store.calendars(for: type)
        guard all.contains(where: { hidden.contains($0.calendarIdentifier) }) else { return nil }
        return all.filter { !hidden.contains($0.calendarIdentifier) }
    }

    func start() {
        status = EKEventStore.authorizationStatus(for: .event)
        switch status {
        case .fullAccess:
            load()
        case .notDetermined:
            requestAccess()
        default:
            break
        }

        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            self?.load()
            self?.loadReminders()
        }
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in self?.load() }
    }

    // MARK: Reminders

    func startReminders() {
        reminderStatus = EKEventStore.authorizationStatus(for: .reminder)
        if reminderStatus == .fullAccess { loadReminders() }
    }

    func requestReminderAccess() {
        store.requestFullAccessToReminders { [weak self] _, _ in
            DispatchQueue.main.async {
                self?.reminderStatus = EKEventStore.authorizationStatus(for: .reminder)
                self?.loadReminders()
            }
        }
    }

    func loadReminders() {
        guard reminderStatus == .fullAccess else { return }
        reminderLists = sources(for: .reminder)
        let lists = enabledCalendars(for: .reminder)
        if lists?.isEmpty == true { reminders = []; return }
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: lists)
        store.fetchReminders(matching: predicate) { [weak self] result in
            let items = (result ?? [])
                .sorted { lhs, rhs in
                    let l = lhs.dueDateComponents?.date ?? .distantFuture
                    let r = rhs.dueDateComponents?.date ?? .distantFuture
                    return l < r
                }
                .prefix(6)
                .map { Reminder(id: $0.calendarItemIdentifier, title: $0.title ?? L("Untitled"),
                                due: $0.dueDateComponents?.date, color: $0.calendar.color ?? .systemOrange) }
            DispatchQueue.main.async { self?.reminders = Array(items) }
        }
    }

    func complete(_ reminder: Reminder) {
        guard let item = store.calendarItem(withIdentifier: reminder.id) as? EKReminder else { return }
        item.isCompleted = true
        try? store.save(item, commit: true)
        reminders.removeAll { $0.id == reminder.id }
    }

    func openReminders() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.reminders") {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    func requestAccess() {
        store.requestFullAccessToEvents { [weak self] _, _ in
            DispatchQueue.main.async {
                self?.status = EKEventStore.authorizationStatus(for: .event)
                self?.load()
            }
        }
    }

    func load() {
        guard status == .fullAccess else { return }
        eventCalendars = sources(for: .event)
        let calendars = enabledCalendars(for: .event)
        if calendars?.isEmpty == true { events = []; return }
        let now = Date()
        let end = Calendar.current.date(byAdding: .day, value: 2, to: Calendar.current.startOfDay(for: now)) ?? now
        let predicate = store.predicateForEvents(withStart: now, end: end, calendars: calendars)
        events = store.events(matching: predicate)
            .filter { $0.endDate > now }
            .sorted { $0.startDate < $1.startDate }
            .prefix(5)
            .map { event in
                Event(id: event.eventIdentifier ?? UUID().uuidString,
                      title: event.title ?? L("Untitled"),
                      start: event.startDate,
                      end: event.endDate,
                      isAllDay: event.isAllDay,
                      color: event.calendar.color ?? .systemBlue,
                      location: event.location?.components(separatedBy: .newlines).first,
                      meetingURL: Self.meetingLink(in: event))
            }
    }

    /// The next timed event that starts within `minutes` (or started less than a minute ago).
    func upcoming(within minutes: Int, at date: Date = Date()) -> Event? {
        events.first { event in
            !event.isAllDay && event.start.timeIntervalSince(date) <= Double(minutes) * 60
                && event.start.timeIntervalSince(date) > -60
        }
    }

    func openCalendar(at date: Date? = nil) {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }
}
