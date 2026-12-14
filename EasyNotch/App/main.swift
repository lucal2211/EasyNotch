import AppKit

let arguments = CommandLine.arguments
if let index = arguments.firstIndex(of: "--hook") {
    let agent = arguments.indices.contains(index + 1) ? arguments[index + 1] : "claude"
    HookForwarder.run(agent: agent)
}

// `EasyNotch --show <tab>` opens the notch of the running app (for Shortcuts), `--hide` closes it
// `--timer <minutes>` starts a countdown, `--timer stop` stops it
// `--focus` starts a Pomodoro focus block, `--focus stop` stops it
// Diagnostics: `--debug-click <x> <y>` clicks at a point in the notch window (origin bottom left)
if let index = arguments.firstIndex(of: "--debug-click"), arguments.count > index + 2 {
    DistributedNotificationCenter.default().postNotificationName(
        AppDelegate.showNotification, object: "click:\(arguments[index + 1]),\(arguments[index + 2])",
        userInfo: nil, deliverImmediately: true)
    RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    exit(0)
}

if let index = arguments.firstIndex(where: { $0 == "--show" || $0 == "--hide" || $0 == "--timer" || $0 == "--focus" }) {
    let value = arguments.indices.contains(index + 1) ? arguments[index + 1] : nil
    let tab: String
    switch arguments[index] {
    case "--hide": tab = "hide"
    case "--timer": tab = "timer:" + (value ?? "5")
    case "--focus": tab = "focus:" + (value ?? "start")
    default: tab = value ?? "home"
    }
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
