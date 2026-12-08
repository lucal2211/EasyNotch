import AppKit
import Combine

/// A countdown timer and a stopwatch. Only one runs at a time.
final class TimerService: ObservableObject {
    enum Mode: Equatable { case timer, stopwatch }

    @Published private(set) var mode: Mode?
    @Published private(set) var isPaused = false
    @Published private(set) var duration: TimeInterval = 0

    /// Called when a countdown reaches zero.
    var onFinished: (() -> Void)?

    private var endDate: Date?
    private var startDate: Date?
    private var pausedValue: TimeInterval = 0
    private var finishWork: DispatchWorkItem?

    var isActive: Bool { mode != nil }

    func startTimer(minutes: Double) {
        stop()
        duration = minutes * 60
        mode = .timer
        endDate = Date().addingTimeInterval(duration)
        scheduleFinish()
    }

    func startStopwatch() {
        stop()
        mode = .stopwatch
        startDate = Date()
    }

    func togglePause() {
        guard let mode else { return }
        if isPaused {
            if mode == .timer {
                endDate = Date().addingTimeInterval(pausedValue)
                scheduleFinish()
            } else {
                startDate = Date().addingTimeInterval(-pausedValue)
            }
            isPaused = false
        } else {
            pausedValue = mode == .timer ? remaining() : elapsed()
            finishWork?.cancel()
            isPaused = true
        }
    }

    func stop() {
        finishWork?.cancel()
        mode = nil
        isPaused = false
        endDate = nil
        startDate = nil
    }

    /// Seconds left on the countdown.
    func remaining(at date: Date = Date()) -> TimeInterval {
        if isPaused { return pausedValue }
        guard let endDate else { return 0 }
        return max(0, endDate.timeIntervalSince(date))
    }

    /// Seconds on the stopwatch.
    func elapsed(at date: Date = Date()) -> TimeInterval {
        if isPaused { return pausedValue }
        guard let startDate else { return 0 }
        return date.timeIntervalSince(startDate)
    }

    /// The value to show: remaining time for the timer, elapsed time for the stopwatch.
    func display(at date: Date = Date()) -> String {
        Self.format(mode == .timer ? remaining(at: date) : elapsed(at: date))
    }

    static func format(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded(.down))
        if total >= 3600 {
            return String(format: "%d:%02d:%02d", total / 3600, total / 60 % 60, total % 60)
        }
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private func scheduleFinish() {
        finishWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.mode == .timer, !self.isPaused else { return }
            self.stop()
            NSSound(named: "Glass")?.play()
            self.onFinished?()
        }
        finishWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + remaining(), execute: work)
    }
}
