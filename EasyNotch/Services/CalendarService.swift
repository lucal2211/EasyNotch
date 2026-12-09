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
    }

    struct Reminder: Identifiable, Equatable {
        let id: String
        let title: String
        let due: Date?
        let color: NSColor
    }

    @Published private(set) var events: [Event] = []
    @Published private(set) var status = EKEventStore.authorizationStatus(for: .event)
    @Published private(set) var reminders: [Reminder] = []
    @Published private(set) var reminderStatus = EKEventStore.authorizationStatus(for: .reminder)

    private let store = EKEventStore()
    private var timer: Timer?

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
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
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
        let now = Date()
        let end = Calendar.current.date(byAdding: .day, value: 2, to: Calendar.current.startOfDay(for: now)) ?? now
        let predicate = store.predicateForEvents(withStart: now, end: end, calendars: nil)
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
                      color: event.calendar.color ?? .systemBlue)
            }
    }

    func openCalendar(at date: Date? = nil) {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }
}
