import AppKit

extension NSScreen {
    /// True for displays with a camera housing (MacBook built-in screens since 2021).
    var hasNotch: Bool {
        safeAreaInsets.top > 0 && auxiliaryTopLeftArea != nil && auxiliaryTopRightArea != nil
    }

    /// Size of the physical notch in points. Falls back to a virtual notch on other screens.
    var notchSize: CGSize {
        if hasNotch, let left = auxiliaryTopLeftArea, let right = auxiliaryTopRightArea {
            let width = frame.width - left.width - right.width
            return CGSize(width: width, height: safeAreaInsets.top)
        }
        let menuBarHeight = max(frame.maxY - visibleFrame.maxY, NSStatusBar.system.thickness)
        return CGSize(width: 190, height: menuBarHeight)
    }

    /// The screen EasyNotch lives on, by the setting in Appearance → Display.
    static var notchScreen: NSScreen? {
        switch AppSettings.shared.displayChoice {
        case .builtIn:
            return screens.first(where: \.hasNotch) ?? screens.first
        case .main:
            // The first screen is the one with the menu bar in System Settings → Displays
            return screens.first
        case .mouse:
            let mouse = NSEvent.mouseLocation
            return screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? screens.first
        }
    }
}
