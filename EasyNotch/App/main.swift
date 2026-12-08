import AppKit

let arguments = CommandLine.arguments
if let index = arguments.firstIndex(of: "--hook") {
    let agent = arguments.indices.contains(index + 1) ? arguments[index + 1] : "claude"
    HookForwarder.run(agent: agent)
}

// `EasyNotch --show <tab>` opens the notch of the running app (for Shortcuts), `--hide` closes it
if let index = arguments.firstIndex(where: { $0 == "--show" || $0 == "--hide" }) {
    let tab = arguments[index] == "--hide" ? "hide" : (arguments.indices.contains(index + 1) ? arguments[index + 1] : "home")
    DistributedNotificationCenter.default().postNotificationName(
        AppDelegate.showNotification, object: tab, userInfo: nil, deliverImmediately: true)
    RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
