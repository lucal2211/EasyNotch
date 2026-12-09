import Foundation

/// `EasyNotch --hook <agent>` is what Claude Code / Codex run as a hook.
/// It reads the event JSON from stdin, keeps only the fields the notch needs
/// and forwards them to the running app. It always exits 0 and only writes to
/// stdout to answer a permission request the user decided in the notch.
enum HookForwarder {
    static let decisionNotification = Notification.Name("de.luca.easynotch.agent-decision")

    static func run(agent: String) -> Never {
        let input = FileHandle.standardInput.readDataToEndOfFile()
        guard let json = try? JSONSerialization.jsonObject(with: input) as? [String: Any] else { exit(0) }

        var slim: [String: Any] = [:]
        for key in ["hook_event_name", "session_id", "cwd", "tool_name", "message", "error"] {
            if let value = json[key] as? String { slim[key] = String(value.prefix(300)) }
        }
        if let prompt = json["prompt"] as? String { slim["prompt"] = String(prompt.prefix(200)) }
        if let summary = summary(of: json["tool_input"]) { slim["tool_summary"] = summary }

        // Permission requests wait for an answer from the notch
        let isPermission = json["hook_event_name"] as? String == "PermissionRequest" && agent == "claude"
        let requestID = UUID().uuidString
        if isPermission { slim["request_id"] = requestID }

        let waiter = DecisionWaiter(requestID: requestID)
        if isPermission {
            DistributedNotificationCenter.default().addObserver(waiter, selector: #selector(DecisionWaiter.received(_:)),
                                                                name: decisionNotification, object: requestID,
                                                                suspensionBehavior: .deliverImmediately)
        }

        guard let data = try? JSONSerialization.data(withJSONObject: slim),
              let payload = String(data: data, encoding: .utf8) else { exit(0) }
        DistributedNotificationCenter.default().postNotificationName(
            AgentService.hookNotification, object: agent, userInfo: ["payload": payload], deliverImmediately: true)

        guard isPermission else {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            exit(0)
        }

        // The app confirms quickly if it shows the request. No answer → the normal terminal prompt appears.
        wait(until: Date().addingTimeInterval(0.8)) { waiter.acknowledged }
        guard waiter.acknowledged else { exit(0) }

        wait(until: Date().addingTimeInterval(55)) { waiter.behavior != nil }
        if let behavior = waiter.behavior, behavior == "allow" || behavior == "deny" {
            var decision: [String: Any] = ["behavior": behavior]
            if behavior == "deny" { decision["message"] = "Denied from EasyNotch." }
            let output: [String: Any] = ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": decision]]
            if let data = try? JSONSerialization.data(withJSONObject: output) {
                FileHandle.standardOutput.write(data)
            }
        }
        exit(0)
    }

    private static func wait(until deadline: Date, while condition: () -> Bool) {
        while !condition() && Date() < deadline {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        }
    }

    /// A short, readable description of what the tool wants to do.
    private static func summary(of input: Any?) -> String? {
        guard let input = input as? [String: Any] else { return nil }
        for key in ["command", "file_path", "url", "pattern", "path", "query", "description"] {
            if let value = input[key] as? String, !value.isEmpty { return String(value.prefix(200)) }
        }
        return nil
    }
}

private final class DecisionWaiter: NSObject {
    let requestID: String
    var acknowledged = false
    var behavior: String?

    init(requestID: String) {
        self.requestID = requestID
    }

    @objc func received(_ notification: Notification) {
        guard notification.object as? String == requestID else { return }
        let info = notification.userInfo ?? [:]
        if info["type"] as? String == "ack" {
            acknowledged = true
        } else if let behavior = info["behavior"] as? String {
            acknowledged = true
            self.behavior = behavior
        }
    }
}
