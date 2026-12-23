import AppKit
import Combine
import SwiftUI

/// Borderless panel above the menu bar. It may become key so text fields
/// (chat, notification reply) can receive typing.
final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Clicks work right away, even when the panel isn't the key window
/// (otherwise the first click only activates the window and is swallowed).
final class NotchHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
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

        let hosting = NotchHostingView(rootView: rootView)
        hosting.sizingOptions = []
        panel.contentView = hosting

        reposition()
        panel.orderFrontRegardless()

        // A new panel size needs a bigger or smaller window
        sizeObserver = Publishers.CombineLatest3(AppSettings.shared.$panelSize,
                                                 AppSettings.shared.$customPanelWidth,
                                                 AppSettings.shared.$customPanelHeight)
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in DispatchQueue.main.async { self?.reposition() } }

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            self?.reposition()
        }

        schedulePolling(fast: true)
    }

    /// 30 Hz while the pointer is near the notch (smooth hover), 5 Hz otherwise to save energy.
    private var pollsFast = true

    private func schedulePolling(fast: Bool) {
        pollsFast = fast
        pollTimer?.invalidate()
        let timer = Timer(timeInterval: fast ? 1.0 / 30.0 : 1.0 / 5.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
        timer.tolerance = fast ? 0.005 : 0.05
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    /// Whether the pointer is close enough to the top of the notch screen to need fast polling.
    private func pointerNearNotch(_ mouse: NSPoint) -> Bool {
        guard let screen else { return true }
        return viewModel.isExpanded || viewModel.isDropTargeted
            || (mouse.y > screen.frame.maxY - 160 && abs(mouse.x - screen.frame.midX) < 520
                && NSMouseInRect(mouse, screen.frame.insetBy(dx: 0, dy: -2), false))
    }

    private var screen: NSScreen? { NSScreen.notchScreen }
    private var sizeObserver: AnyCancellable?
    private var placedOn: NSScreen?

    func reposition() {
        guard let screen else { return }
        placedOn = screen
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
        let size = viewModel.currentSize()
        return NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height,
                      width: size.width, height: size.height)
    }

    private func tick() {
        guard screen != nil else { return }
        let mouse = NSEvent.mouseLocation
        let near = pointerNearNotch(mouse)
        if near != pollsFast { schedulePolling(fast: near) }
        // Follow the pointer (or a changed setting) to another display
        if let current = screen, current != placedOn {
            placedOn = current
            reposition()
        }

        // Out of the way while an app is in full screen on this display, and on displays
        // without a notch while nothing happens (if the user wants that)
        updateFullscreen()
        let idleVirtual = AppSettings.shared.hideIdleVirtualNotch && screen?.hasNotch == false
            && viewModel.activity == nil && viewModel.persistent == nil
        if idleVirtual && !viewModel.isExpanded && !shapeRect().insetBy(dx: -10, dy: -6).contains(NSEvent.mouseLocation) {
            if panel.alphaValue != 0 { panel.alphaValue = 0 }
            panel.ignoresMouseEvents = true
            hoverStart = nil
            return
        }
        if hiddenForFullscreen && !viewModel.isExpanded {
            if panel.alphaValue != 0 { panel.alphaValue = 0 }
            panel.ignoresMouseEvents = true
            hoverStart = nil
            return
        }
        if panel.alphaValue != 1 { panel.alphaValue = 1 }

        let rect = shapeRect()
        // A little slack so the notch is easy to hit and doesn't flicker at the edge
        let hotRect = viewModel.isExpanded ? rect.insetBy(dx: -12, dy: -14) : rect.insetBy(dx: -10, dy: -6)
        let inside = hotRect.contains(mouse) || viewModel.isResizing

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
                if AppSettings.shared.openMode == .click {
                    if NSEvent.pressedMouseButtons & 1 == 1 { viewModel.setExpanded(true) }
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
            if let since = outsideSince, Date().timeIntervalSince(since) > AppSettings.shared.collapseDelay {
                viewModel.setExpanded(false)
                giveUpKeyFocus()
            }
        }
    }

    private var lastFullscreenCheck = Date.distantPast
    private var hiddenForFullscreen = false

    /// True when the frontmost app has a window covering the whole notch screen (full screen).
    /// Window bounds and owners are readable without the screen recording permission.
    private func updateFullscreen() {
        guard Date().timeIntervalSince(lastFullscreenCheck) > 1 else { return }
        lastFullscreenCheck = Date()
        guard AppSettings.shared.hideInFullscreen, let screen,
              let front = NSWorkspace.shared.frontmostApplication,
              front.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            hiddenForFullscreen = false
            return
        }
        let mainHeight = NSScreen.screens.first?.frame.maxY ?? screen.frame.maxY
        let target = CGRect(x: screen.frame.minX, y: mainHeight - screen.frame.maxY,
                            width: screen.frame.width, height: screen.frame.height)
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        hiddenForFullscreen = windows.contains { info in
            guard info[kCGWindowOwnerPID as String] as? pid_t == front.processIdentifier,
                  info[kCGWindowLayer as String] as? Int == 0,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds) else { return false }
            return rect.equalTo(target)
        }
    }

    /// True while the pointer is over the closed notch (or what it currently shows).
    var isPointerOverClosedNotch: Bool {
        !viewModel.isExpanded && panel.alphaValue > 0
            && shapeRect().insetBy(dx: -10, dy: -6).contains(NSEvent.mouseLocation)
    }

    /// Hands the keyboard back to the app the user works in. (Calling resignKey() directly
    /// only posts the notification and leaves AppKit thinking the panel is still key.)
    func giveUpKeyFocus() {
        log.debug("giveUpKeyFocus key=\(self.panel.isKeyWindow)")
        guard panel.isKeyWindow else { return }
        panel.orderOut(nil)
        panel.orderFrontRegardless()
    }

    /// Diagnostics: sends a click straight to the panel.
    func debugClick(at point: CGPoint) {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                                              timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: panel.windowNumber, context: nil,
                                              eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0) {
                panel.sendEvent(event)
            }
        }
    }

    /// Lets text fields in the notch receive keyboard input.
    func makeKey() {
        log.debug("makeKey")
        panel.makeKeyAndOrderFront(nil)
    }
}
