import AppKit
import SwiftUI

/// Borderless panel above the menu bar. It may become key so text fields
/// (chat, notification reply) can receive typing.
final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Places the panel over the notch and decides when it expands, collapses
/// and lets clicks pass through to the menu bar below.
final class NotchPanelController {
    let viewModel: NotchViewModel
    private let panel: NotchPanel
    private var pollTimer: Timer?
    private var hoverStart: Date?
    private var outsideSince: Date?
    private var lastDragCount = NSPasteboard(name: .drag).changeCount
    private weak var nowPlaying: NowPlayingService?

    init(viewModel: NotchViewModel, rootView: some View, nowPlaying: NowPlayingService) {
        self.viewModel = viewModel
        self.nowPlaying = nowPlaying

        panel = NotchPanel(contentRect: .zero,
                           styleMask: [.borderless, .nonactivatingPanel],
                           backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.isMovable = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false

        let hosting = NSHostingView(rootView: rootView)
        hosting.sizingOptions = []
        panel.contentView = hosting

        reposition()
        panel.orderFrontRegardless()

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            self?.reposition()
        }

        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(pollTimer!, forMode: .common)
    }

    private var screen: NSScreen? { NSScreen.notchScreen }

    func reposition() {
        guard let screen else { return }
        viewModel.notchSize = screen.notchSize
        let size = NotchViewModel.windowSize
        let frame = NSRect(x: screen.frame.midX - size.width / 2,
                           y: screen.frame.maxY - size.height,
                           width: size.width, height: size.height)
        panel.setFrame(frame, display: true)
    }

    /// Screen rectangle currently covered by the visible notch shape.
    private func shapeRect() -> NSRect {
        guard let screen else { return .zero }
        let size = viewModel.currentSize(nowPlaying: nowPlaying?.showsInCollapsedNotch ?? false)
        return NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height,
                      width: size.width, height: size.height)
    }

    private func tick() {
        guard screen != nil else { return }
        let mouse = NSEvent.mouseLocation
        let rect = shapeRect()
        // A little slack so the notch is easy to hit and doesn't flicker at the edge
        let hotRect = viewModel.isExpanded ? rect.insetBy(dx: -12, dy: -14) : rect.insetBy(dx: -10, dy: -6)
        let inside = hotRect.contains(mouse)

        panel.ignoresMouseEvents = !inside

        // Files being dragged onto the notch: open the shelf
        let dragCount = NSPasteboard(name: .drag).changeCount
        let dragging = NSEvent.pressedMouseButtons & 1 == 1 && dragCount != lastDragCount
        if NSEvent.pressedMouseButtons & 1 == 0 { lastDragCount = dragCount }

        // A click outside releases a pinned notch (chat, reply)
        if !inside && NSEvent.pressedMouseButtons != 0 && viewModel.isPinned {
            viewModel.isPinned = false
        }

        if inside {
            outsideSince = nil
            // Notification cards are interactive themselves, don't turn them into the full panel
            if !viewModel.isExpanded && viewModel.activity?.isCard != true {
                if dragging && AppSettings.shared.shelfEnabled {
                    viewModel.tab = .shelf
                    viewModel.setExpanded(true)
                    return
                }
                if hoverStart == nil { hoverStart = Date() }
                if let start = hoverStart, Date().timeIntervalSince(start) >= AppSettings.shared.hoverDelay {
                    viewModel.setExpanded(true)
                }
            }
        } else {
            hoverStart = nil
            guard viewModel.isExpanded, !viewModel.isPinned else { return }
            if outsideSince == nil { outsideSince = Date() }
            if let since = outsideSince, Date().timeIntervalSince(since) > 0.3 {
                viewModel.setExpanded(false)
                if panel.isKeyWindow { panel.resignKey() }
            }
        }
    }

    /// Lets text fields in the notch receive keyboard input.
    func makeKey() {
        panel.makeKeyAndOrderFront(nil)
    }
}
