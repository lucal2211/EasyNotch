import AppKit
import SwiftUI

enum NotchTab: String, CaseIterable, Identifiable {
    case home, shelf, clipboard, tools, smart, plugins, agents, chat

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .home: return "house.fill"
        case .shelf: return "tray.full.fill"
        case .clipboard: return "doc.on.clipboard.fill"
        case .tools: return "square.grid.2x2.fill"
        case .smart: return "lightswitch.on.fill"
        case .plugins: return "puzzlepiece.extension.fill"
        case .agents: return "sparkles"
        case .chat: return "bubble.left.and.text.bubble.right.fill"
        }
    }

    var title: String {
        switch self {
        case .home: return L("Home")
        case .shelf: return L("Shelf")
        case .clipboard: return L("Clipboard")
        case .tools: return L("Tools")
        case .smart: return L("Smart Home")
        case .plugins: return L("Plugins")
        case .agents: return L("Agents")
        case .chat: return L("Chat")
        }
    }
}

/// Short-lived content shown in the collapsed notch (Dynamic Island "live activities").
enum LiveActivity: Equatable {
    case volume(level: Float, muted: Bool)
    case brightness(level: Float)
    case power(level: Int, charging: Bool)
    case audioOutput(name: String, symbol: String)
    case notification(BannerNotification)
    case agent(AgentSession)
    case approval(AgentSession)
    /// Generic hint: microphone, camera, Focus, low battery, timer done, text copied …
    case hint(symbol: String, text: String, tint: HintTint)
    /// Motion, doorbell or door sensor with a camera picture (Home Assistant).
    case camera(CameraAlert)

    /// Transient activities only widen the notch; cards grow it downwards.
    var isCard: Bool {
        switch self {
        case .notification, .approval, .camera: return true
        default: return false
        }
    }
}

struct CameraAlert: Equatable {
    let id = UUID()
    var title: String
    var subtitle: String
    var image: NSImage?

    static func == (lhs: CameraAlert, rhs: CameraAlert) -> Bool { lhs.id == rhs.id }
}

enum HintTint: Equatable {
    case white, green, orange, red, blue, yellow
}

/// Content that stays in the closed notch while it lasts.
enum PersistentActivity: Equatable {
    case nowPlaying(lyric: String?)
    case timer
    case showTimer
    case recording
    case keepAwake
    case focus
    case nextEvent(CalendarService.Event)
    case screenRecording
    case captions
    case download(DownloadMonitor.Download)

    /// Grows the notch downwards like a card instead of widening it.
    var isCard: Bool { self == .captions }
}

/// Shared state between the window controller and the SwiftUI views.
final class NotchViewModel: ObservableObject {
    @Published var isExpanded = false
    @Published var tab: NotchTab = .home {
        didSet { log.debug("tab \(oldValue.rawValue, privacy: .public) -> \(self.tab.rawValue, privacy: .public)") }
    }
    @Published private(set) var activity: LiveActivity?
    @Published var isDropTargeted = false
    /// Keeps the notch open while the user types (chat, notification reply).
    @Published var isPinned = false
    @Published var notchSize = CGSize(width: 190, height: 32)
    @Published var persistent: PersistentActivity?

    private var activityWork: DispatchWorkItem?

    /// True while the user drags the resize grip (no spring animation, stays open).
    @Published var isResizing = false

    static var expandedSize: CGSize { AppSettings.shared.panelSize.size }
    /// The transparent window fits the largest possible panel plus room for the shadow, so it never
    /// has to move while the user resizes the panel. Clicks outside the shape pass through anyway.
    static let windowSize = CGSize(width: PanelSize.widthRange.upperBound + 120,
                                   height: PanelSize.heightRange.upperBound + 100)
    static let wingWidth: CGFloat = 76

    /// Size of the black notch shape right now.
    func currentSize() -> CGSize {
        if isExpanded { return Self.expandedSize }
        switch activity {
        case .notification?:
            return CGSize(width: 460, height: notchSize.height + 92)
        case .approval?:
            return CGSize(width: 480, height: notchSize.height + 104)
        case .camera?:
            return CGSize(width: 440, height: notchSize.height + 176)
        case .hint?:
            return CGSize(width: notchSize.width + 2 * 110, height: notchSize.height)
        case .some:
            return CGSize(width: notchSize.width + 2 * Self.wingWidth, height: notchSize.height)
        case nil:
            switch persistent {
            case .nowPlaying(let lyric?) where !lyric.isEmpty:
                return CGSize(width: notchSize.width + 2 * 150, height: notchSize.height)
            case .nowPlaying:
                return CGSize(width: notchSize.width + 2 * (notchSize.height + 10), height: notchSize.height)
            case .showTimer:
                return CGSize(width: notchSize.width + 2 * 96, height: notchSize.height)
            case .timer, .focus, .screenRecording, .download:
                return CGSize(width: notchSize.width + 2 * Self.wingWidth, height: notchSize.height)
            case .nextEvent:
                return CGSize(width: notchSize.width + 2 * 150, height: notchSize.height)
            case .captions:
                return CGSize(width: 640, height: notchSize.height + 58)
            case .recording, .keepAwake:
                return CGSize(width: notchSize.width + 2 * (notchSize.height + 4), height: notchSize.height)
            case nil:
                return notchSize
            }
        }
    }

    func show(_ newActivity: LiveActivity, for duration: TimeInterval) {
        activityWork?.cancel()
        withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) {
            activity = newActivity
        }
        scheduleClear(after: duration)
    }

    /// Keeps the current activity on screen (e.g. while the pointer is over a notification).
    func holdActivity(_ hold: Bool) {
        if hold {
            activityWork?.cancel()
        } else if activity != nil {
            scheduleClear(after: 3)
        }
    }

    private func scheduleClear(after duration: TimeInterval) {
        activityWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            withAnimation(.spring(response: 0.38, dampingFraction: 0.85)) {
                self?.activity = nil
            }
        }
        activityWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    func clearActivity() {
        activityWork?.cancel()
        withAnimation(.spring(response: 0.38, dampingFraction: 0.85)) { activity = nil }
    }

    func setExpanded(_ value: Bool) {
        guard value != isExpanded else { return }
        log.debug("setExpanded \(value) tab=\(self.tab.rawValue, privacy: .public)")
        if value && AppSettings.shared.hapticsEnabled {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        if value && !AppSettings.shared.rememberLastTab { tab = .home }
        withAnimation(.spring(response: 0.42, dampingFraction: 0.8)) {
            isExpanded = value
            if !value { isPinned = false }
        }
    }
}
