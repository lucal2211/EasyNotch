import AppKit
import SwiftUI

enum NotchTab: String, CaseIterable, Identifiable {
    case home, shelf, clipboard, agents, chat

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .home: return "house.fill"
        case .shelf: return "tray.full.fill"
        case .clipboard: return "doc.on.clipboard.fill"
        case .agents: return "sparkles"
        case .chat: return "bubble.left.and.text.bubble.right.fill"
        }
    }

    var title: String {
        switch self {
        case .home: return L("Home")
        case .shelf: return L("Shelf")
        case .clipboard: return L("Clipboard")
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

    /// Transient activities only widen the notch; notifications grow it downwards.
    var isCard: Bool {
        if case .notification = self { return true }
        return false
    }
}

/// Shared state between the window controller and the SwiftUI views.
final class NotchViewModel: ObservableObject {
    @Published var isExpanded = false
    @Published var tab: NotchTab = .home
    @Published private(set) var activity: LiveActivity?
    @Published var isDropTargeted = false
    /// Keeps the notch open while the user types (chat, notification reply).
    @Published var isPinned = false
    @Published var notchSize = CGSize(width: 190, height: 32)

    private var activityWork: DispatchWorkItem?

    static let expandedSize = CGSize(width: 620, height: 250)
    static let windowSize = CGSize(width: 720, height: 340)
    static let wingWidth: CGFloat = 76

    /// Size of the black notch shape right now.
    func currentSize(nowPlaying: Bool) -> CGSize {
        if isExpanded { return Self.expandedSize }
        switch activity {
        case .notification?:
            return CGSize(width: 440, height: notchSize.height + 86)
        case .some:
            return CGSize(width: notchSize.width + 2 * Self.wingWidth, height: notchSize.height)
        case nil:
            if nowPlaying {
                return CGSize(width: notchSize.width + 2 * (notchSize.height + 10), height: notchSize.height)
            }
            return notchSize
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
        if value && AppSettings.shared.hapticsEnabled {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        withAnimation(.spring(response: 0.42, dampingFraction: 0.8)) {
            isExpanded = value
            if !value { isPinned = false }
        }
    }
}
