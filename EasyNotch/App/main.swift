import AppKit

let arguments = CommandLine.arguments
if let index = arguments.firstIndex(of: "--hook") {
    let agent = arguments.indices.contains(index + 1) ? arguments[index + 1] : "claude"
    HookForwarder.run(agent: agent)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
