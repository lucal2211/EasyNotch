import Foundation
import Combine

/// Usage of Claude Code and Codex, read from their local session logs.
/// - Codex writes its real rate-limit percentages into the session logs.
/// - Claude Code only logs token counts, so EasyNotch shows those for the
///   current 5-hour window and the last 7 days (an estimate, not the official limit).
final class UsageService: ObservableObject {
    struct Limit: Equatable {
        var usedPercent: Double
        var windowMinutes: Int?
        var resetsAt: Date?
    }

    struct CodexUsage: Equatable {
        var primary: Limit?
        var secondary: Limit?
        var updated: Date
    }

    struct ClaudeUsage: Equatable {
        var tokens5h: Int
        var tokens7d: Int
        var windowStart: Date?
    }

    @Published private(set) var codex: CodexUsage?
    @Published private(set) var claude: ClaudeUsage?
    @Published private(set) var isLoading = false

    private let queue = DispatchQueue(label: "easynotch.usage", qos: .utility)
    private var timer: Timer?
    private let home = FileManager.default.homeDirectoryForCurrentUser

    func start() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 180, repeats: true) { [weak self] _ in self?.refresh() }
    }

    func refresh() {
        guard !isLoading else { return }
        isLoading = true
        queue.async { [weak self] in
            guard let self else { return }
            let codex = self.readCodex()
            let claude = self.readClaude()
            DispatchQueue.main.async {
                self.codex = codex
                self.claude = claude
                self.isLoading = false
            }
        }
    }

    // MARK: Codex

    private func readCodex() -> CodexUsage? {
        let root = home.appendingPathComponent(".codex/sessions")
        guard let newest = newestFiles(in: root, suffix: ".jsonl", maxAgeDays: 7).first,
              let text = tail(of: newest, bytes: 512 * 1024) else { return nil }

        for line in text.split(separator: "\n").reversed() where line.contains("rate_limits") {
            guard let data = line.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: data),
                  let limits = Self.find(key: "rate_limits", in: json) as? [String: Any] else { continue }
            let modified = (try? newest.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
            return CodexUsage(primary: Self.limit(limits["primary"], loggedAt: modified),
                              secondary: Self.limit(limits["secondary"], loggedAt: modified),
                              updated: modified)
        }
        return nil
    }

    private static func limit(_ value: Any?, loggedAt: Date) -> Limit? {
        guard let dict = value as? [String: Any],
              let used = (dict["used_percent"] as? NSNumber)?.doubleValue else { return nil }
        var resets: Date?
        if let at = (dict["resets_at"] as? NSNumber)?.doubleValue {
            resets = Date(timeIntervalSince1970: at)
        } else if let seconds = (dict["resets_in_seconds"] as? NSNumber)?.doubleValue {
            resets = loggedAt.addingTimeInterval(seconds)
        }
        return Limit(usedPercent: used, windowMinutes: (dict["window_minutes"] as? NSNumber)?.intValue, resetsAt: resets)
    }

    private static func find(key: String, in object: Any) -> Any? {
        if let dict = object as? [String: Any] {
            if let value = dict[key] { return value }
            for value in dict.values { if let found = find(key: key, in: value) { return found } }
        } else if let array = object as? [Any] {
            for value in array { if let found = find(key: key, in: value) { return found } }
        }
        return nil
    }

    // MARK: Claude Code

    private func readClaude() -> ClaudeUsage? {
        let root = home.appendingPathComponent(".claude/projects")
        let files = newestFiles(in: root, suffix: ".jsonl", maxAgeDays: 7)
        guard !files.isEmpty else { return nil }

        let now = Date()
        let weekAgo = now.addingTimeInterval(-7 * 24 * 3600)
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        var entries: [(Date, Int)] = []
        var seenMessages = Set<String>()

        for file in files {
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
            for line in text.split(separator: "\n") where line.contains("\"usage\"") {
                guard let data = line.data(using: .utf8),
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let stamp = json["timestamp"] as? String,
                      let date = iso.date(from: stamp), date > weekAgo,
                      let message = json["message"] as? [String: Any],
                      let usage = message["usage"] as? [String: Any] else { continue }

                // Streaming writes the same message several times
                let key = "\(message["id"] as? String ?? "")|\(json["requestId"] as? String ?? "")"
                if key != "|" {
                    guard seenMessages.insert(key).inserted else { continue }
                }

                let tokens = ["input_tokens", "output_tokens", "cache_creation_input_tokens"]
                    .compactMap { (usage[$0] as? NSNumber)?.intValue }
                    .reduce(0, +)
                entries.append((date, tokens))
            }
        }

        entries.sort { $0.0 < $1.0 }

        // Claude's limit windows last 5 hours from the first message after a gap
        var windowStart: Date?
        for (date, _) in entries {
            if let start = windowStart, date.timeIntervalSince(start) < 5 * 3600 { continue }
            windowStart = date
        }
        if let start = windowStart, now.timeIntervalSince(start) >= 5 * 3600 { windowStart = nil }

        let tokens5h = windowStart.map { start in entries.filter { $0.0 >= start }.map(\.1).reduce(0, +) } ?? 0
        let tokens7d = entries.map(\.1).reduce(0, +)
        return ClaudeUsage(tokens5h: tokens5h, tokens7d: tokens7d, windowStart: windowStart)
    }

    // MARK: Files

    private func newestFiles(in root: URL, suffix: String, maxAgeDays: Double) -> [URL] {
        guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey],
                                                             options: [.skipsHiddenFiles]) else { return [] }
        let cutoff = Date().addingTimeInterval(-maxAgeDays * 24 * 3600)
        var result: [(URL, Date)] = []
        for case let url as URL in enumerator where url.lastPathComponent.hasSuffix(suffix) {
            let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            if date > cutoff { result.append((url, date)) }
        }
        return result.sorted { $0.1 > $1.1 }.map(\.0)
    }

    private func tail(of url: URL, bytes: Int) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        let offset = size > UInt64(bytes) ? size - UInt64(bytes) : 0
        try? handle.seek(toOffset: offset)
        guard let data = try? handle.readToEnd() else { return nil }
        return String(decoding: data, as: UTF8.self)
    }
}
