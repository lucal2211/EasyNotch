import AppKit
import Combine

enum AgentKind: String, CaseIterable {
    case claude, codex

    var title: String {
        switch self {
        case .claude: return "Claude Code"
        case .codex: return "Codex"
        }
    }

    var color: NSColor {
        switch self {
        case .claude: return NSColor(red: 0.85, green: 0.47, blue: 0.34, alpha: 1)
        case .codex: return NSColor(red: 0.35, green: 0.62, blue: 1.0, alpha: 1)
        }
    }

    /// Where the agent reads its hooks from.
    var hooksFile: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        switch self {
        case .claude: return home.appendingPathComponent(".claude/settings.json")
        case .codex: return home.appendingPathComponent(".codex/hooks.json")
        }
    }

    var events: [String] {
        switch self {
        case .claude:
            return ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "Notification",
                    "PermissionRequest", "Stop", "SessionEnd"]
        case .codex:
            return ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "PermissionRequest", "Stop", "SessionEnd"]
        }
    }
}

struct AgentSession: Identifiable, Equatable {
    enum Status: Equatable {
        case idle, working, waiting, done, failed
    }

    /// A permission request that can be answered from the notch.
    struct Approval: Equatable {
        let id: String
        let tool: String
        let summary: String
    }

    let id: String
    let kind: AgentKind
    var project: String
    var cwd: String
    var status: Status
    var detail: String
    var started: Date
    var updated: Date
    var approval: Approval?
}

/// Tracks Claude Code and Codex sessions through their lifecycle hooks.
/// The hook runs `EasyNotch --hook <agent>`, which forwards the JSON it gets
/// on stdin as a distributed notification (see main.swift).
final class AgentService: ObservableObject {
    static let hookNotification = Notification.Name("de.luca.easynotch.agent-hook")

    @Published private(set) var sessions: [AgentSession] = []
    @Published private(set) var installed: [AgentKind: Bool] = [:]

    /// Called when a session starts waiting for the user or finishes.
    var onAttention: ((AgentSession) -> Void)?

    private var cleanupTimer: Timer?

    func start() {
        refreshInstalled()
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(received(_:)),
                                                            name: Self.hookNotification, object: nil,
                                                            suspensionBehavior: .deliverImmediately)
        cleanupTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            self?.cleanup()
        }
    }

    // MARK: Hook events

    @objc private func received(_ notification: Notification) {
        guard let kind = (notification.object as? String).flatMap(AgentKind.init(rawValue:)),
              let payload = notification.userInfo?["payload"] as? String,
              let data = payload.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let event = json["hook_event_name"] as? String,
              let sessionID = json["session_id"] as? String else { return }
        DispatchQueue.main.async { self.handle(kind: kind, event: event, sessionID: sessionID, json: json) }
    }

    private func handle(kind: AgentKind, event: String, sessionID: String, json: [String: Any]) {
        let cwd = json["cwd"] as? String ?? ""
        let now = Date()
        var session = sessions.first { $0.id == sessionID } ?? AgentSession(
            id: sessionID, kind: kind, project: URL(fileURLWithPath: cwd).lastPathComponent,
            cwd: cwd, status: .idle, detail: L("Started"), started: now, updated: now)
        let previous = session.status
        let hadApproval = session.approval != nil
        session.updated = now
        if event != "PermissionRequest" && event != "Notification" { session.approval = nil }

        switch event {
        case "SessionEnd":
            sessions.removeAll { $0.id == sessionID }
            return
        case "SessionStart":
            session.status = .idle
            session.detail = L("Ready")
        case "UserPromptSubmit":
            session.status = .working
            session.started = now
            session.detail = (json["prompt"] as? String).map { String($0.prefix(80)) } ?? L("Working")
        case "PreToolUse", "PostToolUse":
            session.status = .working
            if let tool = json["tool_name"] as? String { session.detail = tool }
        case "PostToolUseFailure", "StopFailure":
            session.status = .failed
            session.detail = json["error"] as? String ?? L("Failed")
        case "Notification":
            session.status = .waiting
            session.detail = json["message"] as? String ?? L("Waiting for you")
        case "PermissionRequest":
            session.status = .waiting
            let tool = json["tool_name"] as? String ?? ""
            session.detail = tool.isEmpty ? L("Needs permission") : LF("Needs permission: %@", tool)
            if let requestID = json["request_id"] as? String, AppSettings.shared.approvalsEnabled {
                session.approval = AgentSession.Approval(id: requestID, tool: tool,
                                                         summary: json["tool_summary"] as? String ?? "")
                Self.post(requestID, ["type": "ack"])
            }
        case "Stop":
            session.status = .done
            session.detail = L("Finished")
        default:
            break
        }

        if let index = sessions.firstIndex(where: { $0.id == sessionID }) {
            sessions[index] = session
        } else {
            sessions.insert(session, at: 0)
        }
        // Sessions that need attention first
        sessions.sort { rank($0) < rank($1) || (rank($0) == rank($1) && $0.updated > $1.updated) }

        let newApproval = session.approval != nil && !hadApproval
        if newApproval || (previous != session.status && (session.status == .waiting || session.status == .done || session.status == .failed)) {
            onAttention?(session)
        }
    }

    private func rank(_ session: AgentSession) -> Int {
        switch session.status {
        case .waiting: return 0
        case .failed: return 1
        case .working: return 2
        case .done: return 3
        case .idle: return 4
        }
    }

    private func cleanup() {
        let now = Date()
        sessions.removeAll { session in
            let age = now.timeIntervalSince(session.updated)
            switch session.status {
            case .done, .failed: return age > 30 * 60
            case .idle: return age > 2 * 60 * 60
            default: return age > 6 * 60 * 60
            }
        }
    }

    /// Answers a permission request: "allow", "deny", or "ask" (show the prompt in the terminal).
    func decide(_ session: AgentSession, _ behavior: String) {
        guard let approval = session.approval else { return }
        Self.post(approval.id, ["type": "decision", "behavior": behavior])
        if let index = sessions.firstIndex(where: { $0.id == session.id }) {
            sessions[index].approval = nil
            sessions[index].status = behavior == "deny" ? .idle : .working
            sessions[index].detail = behavior == "allow" ? L("Allowed") : behavior == "deny" ? L("Denied") : L("Waiting for you")
        }
    }

    private static func post(_ requestID: String, _ info: [String: String]) {
        DistributedNotificationCenter.default().postNotificationName(
            HookForwarder.decisionNotification, object: requestID, userInfo: info, deliverImmediately: true)
    }

    func dismiss(_ session: AgentSession) {
        sessions.removeAll { $0.id == session.id }
    }

    /// Brings the terminal or editor the agent most likely runs in to the front.
    func focus(_ session: AgentSession) {
        let candidates = ["com.mitchellh.ghostty", "com.googlecode.iterm2", "dev.warp.Warp-Stable",
                          "com.apple.Terminal", "com.todesktop.230313mzl4w4u92", "com.microsoft.VSCode",
                          "com.openai.codex", "com.anthropic.claudefordesktop"]
        for id in candidates {
            if let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first {
                app.activate()
                return
            }
        }
    }

    // MARK: Installing hooks

    private var hookCommand: String {
        let executable = Bundle.main.executableURL?.path ?? "/Applications/EasyNotch.app/Contents/MacOS/EasyNotch"
        return "'\(executable)' --hook"
    }

    private func isOurs(_ command: String) -> Bool {
        command.contains("EasyNotch") && command.contains("--hook")
    }

    func refreshInstalled() {
        for kind in AgentKind.allCases {
            installed[kind] = hookCommands(in: kind).contains(where: isOurs)
        }
    }

    func isAgentPresent(_ kind: AgentKind) -> Bool {
        FileManager.default.fileExists(atPath: kind.hooksFile.deletingLastPathComponent().path)
    }

    private func hookCommands(in kind: AgentKind) -> [String] {
        guard let root = readJSON(kind.hooksFile), let hooks = root["hooks"] as? [String: Any] else { return [] }
        var commands: [String] = []
        for case let groups as [[String: Any]] in hooks.values {
            for group in groups {
                for case let hook as [String: Any] in (group["hooks"] as? [Any] ?? []) {
                    if let command = hook["command"] as? String { commands.append(command) }
                }
            }
        }
        return commands
    }

    /// Adds EasyNotch hooks without touching the user's other settings.
    /// A backup of the file is written first.
    func install(_ kind: AgentKind) throws {
        let file = kind.hooksFile
        var root = readJSON(file) ?? [:]
        try backup(file)
        var hooks = root["hooks"] as? [String: Any] ?? [:]
        let command = "\(hookCommand) \(kind.rawValue)"

        for event in kind.events {
            var groups = (hooks[event] as? [[String: Any]] ?? []).map(removingOurHooks).filter { !isEmptyGroup($0) }
            let timeout = event == "PermissionRequest" ? 60 : 5
            var group: [String: Any] = ["hooks": [["type": "command", "command": command, "timeout": timeout]]]
            if ["PreToolUse", "PostToolUse", "PermissionRequest"].contains(event) { group["matcher"] = "*" }
            groups.append(group)
            hooks[event] = groups
        }
        root["hooks"] = hooks
        try writeJSON(root, to: file)
        refreshInstalled()
    }

    func uninstall(_ kind: AgentKind) throws {
        let file = kind.hooksFile
        guard var root = readJSON(file), var hooks = root["hooks"] as? [String: Any] else { return }
        try backup(file)
        for (event, value) in hooks {
            guard let groups = value as? [[String: Any]] else { continue }
            let cleaned = groups.map(removingOurHooks).filter { !isEmptyGroup($0) }
            hooks[event] = cleaned.isEmpty ? nil : cleaned
        }
        root["hooks"] = hooks
        try writeJSON(root, to: file)
        refreshInstalled()
    }

    private func removingOurHooks(_ group: [String: Any]) -> [String: Any] {
        var group = group
        let hooks = (group["hooks"] as? [[String: Any]] ?? []).filter { !isOurs($0["command"] as? String ?? "") }
        group["hooks"] = hooks
        return group
    }

    private func isEmptyGroup(_ group: [String: Any]) -> Bool {
        (group["hooks"] as? [Any])?.isEmpty ?? true
    }

    private func readJSON(_ url: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    private func writeJSON(_ object: [String: Any], to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: url, options: .atomic)
    }

    private func backup(_ url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let backup = url.appendingPathExtension("easynotch-backup-\(stamp)")
        try FileManager.default.copyItem(at: url, to: backup)
    }
}
