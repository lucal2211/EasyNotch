import AppKit
import Combine

/// Pomodoro: focus blocks and breaks in turns. Every few focus blocks the break is longer.
/// Optionally runs a Shortcut when a focus block starts and when it ends, e.g. to turn
/// a Focus mode on and off (macOS has no public API for that).
final class FocusService: ObservableObject {
    enum Phase: String {
        case work, shortBreak, longBreak

        var title: String {
            switch self {
            case .work: return L("Focus")
            case .shortBreak: return L("Short break")
            case .longBreak: return L("Long break")
            }
        }

        var symbol: String { self == .work ? "brain.head.profile" : "cup.and.saucer.fill" }
        var isBreak: Bool { self != .work }
    }

    @Published private(set) var phase: Phase?
    @Published private(set) var isPaused = false
    /// Focus blocks finished in the current cycle (resets after a long break).
    @Published private(set) var completedInCycle = 0
    @Published private(set) var completedToday = 0
    /// Subject the focus time counts for (empty = none).
    @Published var subject: String = UserDefaults.standard.string(forKey: "focusSubject") ?? "" {
        didSet { UserDefaults.standard.set(subject, forKey: "focusSubject") }
    }
    /// Focus minutes per subject in the current week (resets on Monday).
    @Published private(set) var weekMinutes: [String: Int] = [:]

    /// Called when a phase ends on its own (not when skipped or stopped).
    var onPhaseFinished: ((Phase, Phase) -> Void)?

    private var endDate: Date?
    private var pausedRemaining: TimeInterval = 0
    private(set) var duration: TimeInterval = 0
    private var finishWork: DispatchWorkItem?
    private let settings = AppSettings.shared

    init() {
        let defaults = UserDefaults.standard
        if let day = defaults.object(forKey: "focusDay") as? Date, Calendar.current.isDateInToday(day) {
            completedToday = defaults.integer(forKey: "focusToday")
        }
        if defaults.string(forKey: "focusWeek") == Self.weekKey(),
           let saved = defaults.dictionary(forKey: "focusWeekMinutes") as? [String: Int] {
            weekMinutes = saved
        }
    }

    static func weekKey(_ date: Date = Date()) -> String {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = .current
        let parts = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
        return "\(parts.yearForWeekOfYear ?? 0)-W\(parts.weekOfYear ?? 0)"
    }

    /// Adds finished focus minutes to this week's total for the current subject.
    func log(minutes: Int, at date: Date = Date()) {
        let defaults = UserDefaults.standard
        let week = Self.weekKey(date)
        if defaults.string(forKey: "focusWeek") != week {
            weekMinutes = [:]
            defaults.set(week, forKey: "focusWeek")
        }
        let key = subject.trimmingCharacters(in: .whitespaces).isEmpty ? L("Other") : subject
        weekMinutes[key, default: 0] += minutes
        defaults.set(weekMinutes, forKey: "focusWeekMinutes")
    }

    var weekTotal: Int { weekMinutes.values.reduce(0, +) }

    var isActive: Bool { phase != nil }

    func start() {
        completedInCycle = 0
        begin(.work)
    }

    func stop() {
        let wasWorking = phase == .work
        finishWork?.cancel()
        phase = nil
        isPaused = false
        endDate = nil
        if wasWorking { runShortcut(settings.focusShortcutOff) }
    }

    func togglePause() {
        guard phase != nil else { return }
        if isPaused {
            endDate = Date().addingTimeInterval(pausedRemaining)
            isPaused = false
            schedule()
        } else {
            pausedRemaining = remaining()
            finishWork?.cancel()
            isPaused = true
        }
    }

    /// Ends the current phase now and moves on.
    func skip() {
        guard let phase else { return }
        advance(from: phase, countWork: false)
    }

    func remaining(at date: Date = Date()) -> TimeInterval {
        if isPaused { return pausedRemaining }
        guard let endDate else { return 0 }
        return max(0, endDate.timeIntervalSince(date))
    }

    /// 0 … 1, how much of the current phase is done.
    func progress(at date: Date = Date()) -> Double {
        guard duration > 0 else { return 0 }
        return min(1, max(0, 1 - remaining(at: date) / duration))
    }

    func display(at date: Date = Date()) -> String {
        TimerService.format(remaining(at: date).rounded(.up))
    }

    // MARK: Phases

    private func minutes(for phase: Phase) -> Double {
        switch phase {
        case .work: return Double(settings.focusWorkMinutes)
        case .shortBreak: return Double(settings.focusShortBreakMinutes)
        case .longBreak: return Double(settings.focusLongBreakMinutes)
        }
    }

    private func begin(_ next: Phase, paused: Bool = false) {
        let previous = phase
        phase = next
        duration = max(1, minutes(for: next)) * 60
        if paused {
            isPaused = true
            pausedRemaining = duration
            endDate = nil
            finishWork?.cancel()
        } else {
            isPaused = false
            endDate = Date().addingTimeInterval(duration)
            schedule()
        }
        if next == .work && previous != .work { runShortcut(settings.focusShortcutOn) }
        if next != .work && previous == .work { runShortcut(settings.focusShortcutOff) }
    }

    private func advance(from current: Phase, countWork: Bool) {
        let next: Phase
        if current == .work {
            if countWork {
                completedInCycle += 1
                completedToday += 1
                log(minutes: Int((duration / 60).rounded()))
                UserDefaults.standard.set(Date(), forKey: "focusDay")
                UserDefaults.standard.set(completedToday, forKey: "focusToday")
            }
            next = completedInCycle >= max(1, settings.focusSessionsBeforeLongBreak) ? .longBreak : .shortBreak
        } else {
            if current == .longBreak { completedInCycle = 0 }
            next = .work
        }
        begin(next, paused: !settings.focusAutoContinue)
    }

    private func schedule() {
        finishWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, let phase = self.phase, !self.isPaused else { return }
            NSSound(named: phase == .work ? "Glass" : "Hero")?.play()
            self.advance(from: phase, countWork: true)
            if let next = self.phase { self.onPhaseFinished?(phase, next) }
        }
        finishWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + remaining(), execute: work)
    }

    private func runShortcut(_ name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
        process.arguments = ["run", name]
        try? process.run()
    }
}
