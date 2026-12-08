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

    /// The screen EasyNotch lives on: the built-in display with a notch, otherwise the main screen.
    static var notchScreen: NSScreen? {
        screens.first(where: \.hasNotch) ?? main
    }
}
