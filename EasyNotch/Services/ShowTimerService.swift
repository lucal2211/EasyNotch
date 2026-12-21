import AppKit
import Combine
import SwiftUI

/// Stage timer for events: counts down to a duration or to a clock time ("doors at 19:30"),
/// turns yellow and red near the end and keeps counting into overtime. Can be shown full screen
/// on a second display (e.g. a stage monitor) while the notch keeps a small copy.
final class ShowTimerService: ObservableObject {
    enum Target: Equatable {
        case duration(TimeInterval)
        case clock(Date)
        case countUp
    }

    @Published private(set) var label = ""
    @Published private(set) var target: Target?
    @Published private(set) var isPaused = false
    @Published private(set) var isOnStage = false
    /// Seconds before the end at which the timer turns yellow / red.
    @Published var warnSeconds: TimeInterval = 300
    @Published var alarmSeconds: TimeInterval = 60

    private var start: Date?
    private var pausedAt: Date?
    private var pausedTotal: TimeInterval = 0
    private var stageWindow: NSWindow?

    var isActive: Bool { target != nil }

    // MARK: Control

    func startCountdown(minutes: Double, label: String) {
        begin(.duration(minutes * 60), label: label)
    }

    /// Counts down to the next occurrence of the given time today (or tomorrow if it has passed).
    func startUntil(hour: Int, minute: Int, label: String) {
        let calendar = Calendar.current
        var components = calendar.dateComponents([.year, .month, .day], from: Date())
        components.hour = hour
        components.minute = minute
        guard var date = calendar.date(from: components) else { return }
        if date < Date() { date = calendar.date(byAdding: .day, value: 1, to: date) ?? date }
        begin(.clock(date), label: label)
    }

    func startCountUp(label: String) {
        begin(.countUp, label: label)
    }

    private func begin(_ target: Target, label: String) {
        self.target = target
        self.label = label
        start = Date()
        pausedAt = nil
        pausedTotal = 0
        isPaused = false
    }

    func togglePause() {
        guard target != nil else { return }
        if let pausedAt {
            pausedTotal += Date().timeIntervalSince(pausedAt)
            self.pausedAt = nil
            isPaused = false
        } else {
            pausedAt = Date()
            isPaused = true
        }
    }

    /// Adds (or removes) time while running.
    func add(minutes: Double) {
        switch target {
        case .duration(let seconds)?: target = .duration(max(0, seconds + minutes * 60))
        case .clock(let date)?: target = .clock(date.addingTimeInterval(minutes * 60))
        default: break
        }
    }

    func stop() {
        target = nil
        isPaused = false
        hideStage()
    }

    // MARK: Values

    /// Remaining seconds (negative = overtime); for count-up the elapsed time.
    func value(at date: Date = Date()) -> TimeInterval {
        guard let target, let start else { return 0 }
        let now = pausedAt ?? date
        let elapsed = now.timeIntervalSince(start) - pausedTotal
        switch target {
        case .duration(let seconds): return seconds - elapsed
        case .clock(let end): return end.timeIntervalSince(now)
        case .countUp: return elapsed
        }
    }

    enum Level { case normal, warning, alarm, overtime }

    func level(at date: Date = Date()) -> Level {
        guard let target, target != .countUp else { return .normal }
        let remaining = value(at: date)
        if remaining < 0 { return .overtime }
        if remaining <= alarmSeconds { return .alarm }
        if remaining <= warnSeconds { return .warning }
        return .normal
    }

    func display(at date: Date = Date()) -> String {
        Self.format(value(at: date))
    }

    static func format(_ value: TimeInterval) -> String {
        let total = Int(abs(value).rounded(value >= 0 ? .up : .down))
        let hours = total / 3600, minutes = (total % 3600) / 60, seconds = total % 60
        let sign = value < 0 ? "+" : ""
        return hours > 0 ? String(format: "%@%d:%02d:%02d", sign, hours, minutes, seconds)
                         : String(format: "%@%02d:%02d", sign, minutes, seconds)
    }

    // MARK: Stage display

    /// Shows the timer full screen on the display without the notch (or the main one if there's only one).
    func showStage(on screen: NSScreen? = nil) {
        let screen = screen ?? Self.stageScreen()
        guard let screen else { return }
        hideStage()
        let window = NSWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.level = .statusBar
        window.backgroundColor = .black
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        window.contentView = NSHostingView(rootView: StageTimerView().environmentObject(self))
        window.setFrame(screen.frame, display: true)
        window.orderFrontRegardless()
        stageWindow = window
        isOnStage = true
    }

    func hideStage() {
        stageWindow?.orderOut(nil)
        stageWindow = nil
        isOnStage = false
    }

    func toggleStage() {
        isOnStage ? hideStage() : showStage()
    }

    /// Prefers an external display: the built-in one has the notch and the user's work.
    static func stageScreen() -> NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top == 0 && $0 != NSScreen.main } ?? NSScreen.screens.last
    }

    var hasExternalDisplay: Bool { NSScreen.screens.count > 1 }
}

extension ShowTimerService.Level {
    var color: Color {
        switch self {
        case .normal: return .white
        case .warning: return .yellow
        case .alarm: return .orange
        case .overtime: return .red
        }
    }
}

/// The full-screen stage view: label on top, huge digits, the clock in the corner.
struct StageTimerView: View {
    @EnvironmentObject var show: ShowTimerService

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { context in
            let level = show.level(at: context.date)
            GeometryReader { proxy in
                VStack(spacing: proxy.size.height * 0.03) {
                    if !show.label.isEmpty {
                        Text(show.label)
                            .font(.system(size: proxy.size.height * 0.07, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.75))
                            .lineLimit(1).minimumScaleFactor(0.4)
                    }
                    Text(show.display(at: context.date))
                        .font(.system(size: proxy.size.height * 0.32, weight: .bold).monospacedDigit())
                        .foregroundStyle(level.color)
                        .lineLimit(1).minimumScaleFactor(0.3)
                        .opacity(level == .overtime && Int(context.date.timeIntervalSince1970 * 2) % 2 == 0 ? 0.55 : 1)
                    if show.isPaused {
                        Text(L("Paused")).font(.system(size: proxy.size.height * 0.05, weight: .semibold)).foregroundStyle(.yellow)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .bottomTrailing) {
                    Text(context.date.formatted(date: .omitted, time: .standard))
                        .font(.system(size: proxy.size.height * 0.045, weight: .medium).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.5))
                        .padding(proxy.size.height * 0.04)
                }
            }
        }
        .background(Color.black)
        .onTapGesture(count: 2) { show.hideStage() }
    }
}
