import AppKit
import ApplicationServices
import Combine

struct BannerNotification: Identifiable, Equatable {
    let id: String
    let appName: String
    let title: String
    let body: String
    let date: Date
    let canReply: Bool
    /// Extra buttons the banner offers (e.g. "Accept", "Decline", "Mark as Read"), as raw AX action names.
    var actions: [String] = []

    /// Incoming FaceTime / phone / WhatsApp calls offer accept and decline.
    var isCall: Bool {
        actions.contains { name in
            let title = BannerNotification.title(of: name).lowercased()
            return ["accept", "annehmen", "answer"].contains { title.contains($0) }
        }
    }

    /// "Name:Accept\nTarget:0x0\nSelector:(null)" → "Accept"
    static func title(of action: String) -> String {
        guard action.hasPrefix("Name:") else { return action }
        let rest = action.dropFirst(5)
        return String(rest.split(separator: "\n").first ?? Substring(rest))
    }

    static func == (lhs: BannerNotification, rhs: BannerNotification) -> Bool { lhs.id == rhs.id }

    var appIcon: NSImage? {
        guard !appName.isEmpty,
              let app = NSWorkspace.shared.runningApplications.first(where: { $0.localizedName == appName })
        else { return nil }
        return app.icon
    }
}

/// Mirrors macOS notification banners (WhatsApp, Messages, Telegram …) into the notch.
/// macOS has no API to read other apps' notifications, so this reads the banners of
/// Notification Center through the Accessibility API. Replies go through the banner's
/// own "Reply" action, so they only work while the banner is still on screen.
final class NotificationMirror: ObservableObject {
    @Published private(set) var recent: [BannerNotification] = []

    var onNew: ((BannerNotification) -> Void)?

    private var timer: Timer?
    private var seen: [String: Date] = [:]
    private var liveBanners: [String: AXUIElement] = [:]
    private let queue = DispatchQueue(label: "easynotch.notifications")
    private var scanning = false

    private static let replyNames = ["reply", "antworten"]
    private static let sendNames = ["send", "senden"]

    func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.scan() }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    // MARK: Reading banners

    private func scan() {
        guard Permissions.hasAccessibility, !scanning,
              let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui")
                .first?.processIdentifier else { return }
        scanning = true

        queue.async { [weak self] in
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, 0.3)
            var banners: [(BannerNotification, AXUIElement)] = []
            for window in AX.elements(app, kAXWindowsAttribute) {
                Self.findBanners(in: window, depth: 0, into: &banners)
            }
            DispatchQueue.main.async {
                self?.scanning = false
                self?.process(banners)
            }
        }
    }

    private static func findBanners(in element: AXUIElement, depth: Int,
                                    into result: inout [(BannerNotification, AXUIElement)]) {
        guard depth < 10 else { return }
        let subrole = AX.string(element, kAXSubroleAttribute) ?? ""
        if subrole.hasPrefix("AXNotificationCenterBanner") || subrole.hasPrefix("AXNotificationCenterAlert") {
            if let banner = makeBanner(from: element) { result.append((banner, element)) }
            return
        }
        for child in AX.elements(element, kAXChildrenAttribute) {
            findBanners(in: child, depth: depth + 1, into: &result)
        }
    }

    private static func makeBanner(from element: AXUIElement) -> BannerNotification? {
        var texts: [String] = []
        collectTexts(element, depth: 0, into: &texts)
        texts = texts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !texts.isEmpty else { return nil }

        // The banner's description usually starts with the app name: "WhatsApp, Max, Hi there"
        let description = AX.string(element, kAXDescriptionAttribute) ?? ""
        var appName = description.components(separatedBy: ", ").first ?? ""
        if appName == texts.first { appName = "" }

        let title = texts[0]
        let body = texts.dropFirst().joined(separator: "\n")
        let rawActions = AX.actionNames(element)
        let actions = rawActions.map { $0.lowercased() }
        let canReply = actions.contains { action in replyNames.contains { action.contains($0) } }
        let skipped = replyNames + ["close", "schließen", "show details", "details", "options", "optionen"]
        let extra = rawActions.filter { action in
            guard action.hasPrefix("Name:") else { return false }
            let name = BannerNotification.title(of: action).lowercased()
            return !skipped.contains { name.contains($0) }
        }

        return BannerNotification(id: "\(appName)|\(title)|\(body)", appName: appName, title: title,
                                  body: body, date: Date(), canReply: canReply, actions: Array(extra.prefix(2)))
    }

    private static func collectTexts(_ element: AXUIElement, depth: Int, into texts: inout [String]) {
        guard depth < 8 else { return }
        if AX.string(element, kAXRoleAttribute) == kAXStaticTextRole as String,
           let value = AX.string(element, kAXValueAttribute) {
            texts.append(value)
        }
        for child in AX.elements(element, kAXChildrenAttribute) {
            collectTexts(child, depth: depth + 1, into: &texts)
        }
    }

    private func process(_ banners: [(BannerNotification, AXUIElement)]) {
        liveBanners = Dictionary(banners.map { ($0.0.id, $0.1) }, uniquingKeysWith: { first, _ in first })

        // Forget entries after a minute so the same text can appear again later
        let now = Date()
        seen = seen.filter { now.timeIntervalSince($0.value) < 60 }

        for (banner, _) in banners where seen[banner.id] == nil {
            seen[banner.id] = now
            recent.insert(banner, at: 0)
            if recent.count > 20 { recent.removeLast() }
            onNew?(banner)
        }
    }

    // MARK: Actions

    func isLive(_ notification: BannerNotification) -> Bool {
        liveBanners[notification.id] != nil
    }

    /// Hands the reply to the app through the banner. Returns false if the banner
    /// is gone or offers no reply field. "true" means the app accepted the text,
    /// not that the message was delivered.
    func reply(to notification: BannerNotification, text: String, completion: @escaping (Bool) -> Void) {
        guard let banner = liveBanners[notification.id] else { completion(false); return }

        queue.async {
            let actions = AX.actionNames(banner)
            if let reply = actions.first(where: { name in Self.replyNames.contains { name.lowercased().contains($0) } }) {
                AXUIElementPerformAction(banner, reply as CFString)
                Thread.sleep(forTimeInterval: 0.35)
            }

            guard let field = Self.findTextField(in: banner, depth: 0) else {
                DispatchQueue.main.async { completion(false) }
                return
            }
            AXUIElementSetAttributeValue(field, kAXFocusedAttribute as CFString, kCFBooleanTrue)
            let setResult = AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, text as CFString)
            Thread.sleep(forTimeInterval: 0.1)

            var sent = false
            let bannerActions = AX.actionNames(banner)
            if let send = bannerActions.first(where: { name in Self.sendNames.contains { name.lowercased().contains($0) } }) {
                sent = AXUIElementPerformAction(banner, send as CFString) == .success
            }
            if !sent, let button = Self.findButton(in: banner, named: Self.sendNames, depth: 0) {
                sent = AXUIElementPerformAction(button, kAXPressAction as CFString) == .success
            }
            if !sent {
                sent = AXUIElementPerformAction(field, kAXConfirmAction as CFString) == .success
            }
            let ok = setResult == .success && sent
            DispatchQueue.main.async { completion(ok) }
        }
    }

    /// Runs one of the banner's own buttons, e.g. accepting a call.
    func perform(_ action: String, on notification: BannerNotification) -> Bool {
        guard let banner = liveBanners[notification.id] else { return false }
        return AXUIElementPerformAction(banner, action as CFString) == .success
    }

    /// Opens the notification like a click on the banner, or at least the sending app.
    func open(_ notification: BannerNotification) {
        if let banner = liveBanners[notification.id] {
            AXUIElementPerformAction(banner, kAXPressAction as CFString)
        } else if let app = NSWorkspace.shared.runningApplications.first(where: { $0.localizedName == notification.appName }) {
            app.activate()
        }
    }

    func clear() {
        recent.removeAll()
    }

    private static func findTextField(in element: AXUIElement, depth: Int) -> AXUIElement? {
        guard depth < 10 else { return nil }
        let role = AX.string(element, kAXRoleAttribute)
        if role == kAXTextFieldRole as String || role == kAXTextAreaRole as String { return element }
        for child in AX.elements(element, kAXChildrenAttribute) {
            if let found = findTextField(in: child, depth: depth + 1) { return found }
        }
        return nil
    }

    private static func findButton(in element: AXUIElement, named names: [String], depth: Int) -> AXUIElement? {
        guard depth < 10 else { return nil }
        if AX.string(element, kAXRoleAttribute) == kAXButtonRole as String {
            let label = (AX.string(element, kAXTitleAttribute) ?? AX.string(element, kAXDescriptionAttribute) ?? "").lowercased()
            if names.contains(where: { label.contains($0) }) { return element }
        }
        for child in AX.elements(element, kAXChildrenAttribute) {
            if let found = findButton(in: child, named: names, depth: depth + 1) { return found }
        }
        return nil
    }
}

/// Small helpers around the Accessibility C API.
enum AX {
    static func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value
    }

    static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        value(element, attribute) as? String
    }

    static func elements(_ element: AXUIElement, _ attribute: String) -> [AXUIElement] {
        (value(element, attribute) as? [AXUIElement]) ?? []
    }

    static func actionNames(_ element: AXUIElement) -> [String] {
        var names: CFArray?
        guard AXUIElementCopyActionNames(element, &names) == .success else { return [] }
        return (names as? [String]) ?? []
    }
}
