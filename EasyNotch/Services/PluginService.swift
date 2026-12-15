import AppKit
import Combine

/// Script plugins. Every executable file in the Plugins folder is one card in the Plugins tab.
/// The refresh interval can be part of the name, like `weather.5m.sh` (s, m or h; default 1 minute).
///
/// A plugin prints JSON:
///
///     {"title": "Build", "symbol": "hammer.fill", "items": [
///       {"type": "text", "text": "main is green", "color": "green"},
///       {"type": "value", "label": "Tests", "value": "412 passed"},
///       {"type": "progress", "label": "Coverage", "value": 0.82},
///       {"type": "button", "title": "Deploy", "symbol": "paperplane.fill", "run": "make deploy"},
///       {"type": "toggle", "title": "Night mode", "on": true, "run": "toggle-night.sh"}
///     ]}
///
/// Plain text output also works: every line becomes a text row.
final class PluginService: ObservableObject {
    struct Item: Identifiable, Equatable {
        enum Kind: String { case text, value, progress, button, toggle }
        let id: Int
        let kind: Kind
        var text: String = ""
        var label: String = ""
        var value: String = ""
        var progress: Double = 0
        var symbol: String?
        var color: String?
        var run: String?
        var isOn = false
    }

    struct Plugin: Identifiable, Equatable {
        var id: URL { url }
        let url: URL
        var title: String
        var symbol: String
        var items: [Item] = []
        var error: String?
        var updated: Date?
        let interval: TimeInterval
    }

    @Published private(set) var plugins: [Plugin] = []

    private var timer: Timer?
    private var running: Set<URL> = []
    private var lastRun: [URL: Date] = [:]
    private var folderSource: DispatchSourceFileSystemObject?

    static var folder: URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("EasyNotch/Plugins", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    func start() {
        guard timer == nil else { return }
        reload()
        watchFolder()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        folderSource?.cancel()
        folderSource = nil
    }

    /// Re-reads the folder (new, renamed or removed plugins).
    func reload() {
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)) ?? []
        let executables = files.filter { url in
            !url.lastPathComponent.hasPrefix(".") && FileManager.default.isExecutableFile(atPath: url.path)
                && !url.hasDirectoryPath
        }.sorted { $0.lastPathComponent < $1.lastPathComponent }

        let list = executables.map { url in
            if let existing = plugins.first(where: { $0.url == url }) { return existing }
            return Plugin(url: url, title: Self.displayName(url), symbol: "puzzlepiece.extension.fill",
                          interval: Self.interval(url))
        }
        if list != plugins { plugins = list }
        lastRun = lastRun.filter { key, _ in executables.contains(key) }
        lastListing = Date()
        tick()
    }

    func refresh(_ plugin: Plugin) {
        lastRun[plugin.url] = nil
        tick()
    }

    private func watchFolder() {
        let descriptor = open(Self.folder.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .write, queue: .main)
        source.setEventHandler { [weak self] in self?.reload() }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        folderSource = source
    }

    private var lastListing = Date()

    private func tick() {
        let now = Date()
        // Folder events miss e.g. `chmod +x` on a new script, so look again now and then
        if now.timeIntervalSince(lastListing) > 10 {
            lastListing = now
            reload()
            return
        }
        for plugin in plugins where !running.contains(plugin.url) {
            if let last = lastRun[plugin.url], now.timeIntervalSince(last) < plugin.interval { continue }
            lastRun[plugin.url] = now
            execute(plugin)
        }
    }

    private func execute(_ plugin: Plugin) {
        running.insert(plugin.url)
        let url = plugin.url
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let result = Shell.run(executable: url.path, timeout: 20)
            DispatchQueue.main.async {
                guard let self else { return }
                self.running.remove(url)
                guard let index = self.plugins.firstIndex(where: { $0.url == url }) else { return }
                var updated = self.plugins[index]
                updated.updated = Date()
                if result.status != 0 && result.output.isEmpty {
                    updated.error = result.error.isEmpty ? LF("Exited with code %d", Int(result.status)) : result.error
                } else {
                    updated.error = nil
                    Self.parse(result.output, into: &updated)
                }
                self.plugins[index] = updated
            }
        }
    }

    /// Runs a button's or toggle's command, then refreshes the plugin.
    func perform(_ item: Item, in plugin: Plugin) {
        guard let command = item.run, !command.isEmpty else { return }
        let folder = Self.folder.path
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            _ = Shell.run(command: command, directory: folder, timeout: 60)
            DispatchQueue.main.async { self?.refresh(plugin) }
        }
    }

    // MARK: Parsing

    private static func parse(_ output: String, into plugin: inout Plugin) {
        let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = trimmed.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            plugin.items = trimmed.components(separatedBy: .newlines).prefix(20).enumerated()
                .map { Item(id: $0.offset, kind: .text, text: $0.element) }
            return
        }
        if let title = json["title"] as? String { plugin.title = title }
        if let symbol = json["symbol"] as? String { plugin.symbol = symbol }
        let raw = json["items"] as? [[String: Any]] ?? []
        plugin.items = raw.prefix(30).enumerated().compactMap { index, entry in
            guard let kind = Item.Kind(rawValue: entry["type"] as? String ?? "text") else { return nil }
            var item = Item(id: index, kind: kind)
            item.text = entry["text"] as? String ?? entry["title"] as? String ?? ""
            item.label = entry["label"] as? String ?? ""
            item.value = (entry["value"] as? String) ?? (entry["value"] as? NSNumber)?.stringValue ?? ""
            item.progress = (entry["value"] as? NSNumber)?.doubleValue ?? 0
            item.symbol = entry["symbol"] as? String
            item.color = entry["color"] as? String
            item.run = entry["run"] as? String
            item.isOn = entry["on"] as? Bool ?? false
            return item
        }
    }

    private static func displayName(_ url: URL) -> String {
        let name = url.deletingPathExtension().lastPathComponent
        // Drop the interval part: "weather.5m" → "weather"
        let parts = name.split(separator: ".")
        let base = parts.count > 1 && interval(of: String(parts.last!)) != nil ? parts.dropLast().joined(separator: ".") : name
        return base.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ").capitalized
    }

    private static func interval(_ url: URL) -> TimeInterval {
        let parts = url.deletingPathExtension().lastPathComponent.split(separator: ".")
        guard parts.count > 1, let value = interval(of: String(parts.last!)) else { return 60 }
        return max(2, value)
    }

    private static func interval(of token: String) -> TimeInterval? {
        guard let unit = token.last, let number = Double(token.dropLast()) else { return nil }
        switch unit {
        case "s": return number
        case "m": return number * 60
        case "h": return number * 3600
        default: return nil
        }
    }

    // MARK: Example

    /// Writes a small example plugin so the format is easy to discover.
    func createExample() {
        let url = Self.folder.appendingPathComponent("example.30s.sh")
        let script = #"""
        #!/bin/zsh
        # EasyNotch example plugin. Print JSON (or plain text). Refreshes every 30 s (".30s" in the name).
        disk=$(df -h / | awk 'NR==2 {print $4}')
        used=$(df / | awk 'NR==2 {gsub("%","",$5); print $5/100}')
        cat <<EOF
        {"title": "Example", "symbol": "puzzlepiece.extension.fill", "items": [
          {"type": "value", "label": "Uptime", "value": "$(uptime | sed 's/.*up \([^,]*\),.*/\1/')"},
          {"type": "progress", "label": "Disk used ($disk free)", "value": $used},
          {"type": "button", "title": "Open Plugins folder", "symbol": "folder", "run": "open ."}
        ]}
        EOF
        """#
        try? script.write(to: url, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        reload()
    }
}

/// Runs a process with a timeout and returns its output.
enum Shell {
    struct Result { let status: Int32; let output: String; let error: String }

    static func run(command: String, directory: String? = nil, timeout: TimeInterval) -> Result {
        run(executable: "/bin/zsh", arguments: ["-lc", command], directory: directory, timeout: timeout)
    }

    static func run(executable: String, arguments: [String] = [], directory: String? = nil, timeout: TimeInterval) -> Result {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let directory { process.currentDirectoryURL = URL(fileURLWithPath: directory) }
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err
        do { try process.run() } catch { return Result(status: -1, output: "", error: error.localizedDescription) }

        let deadline = DispatchTime.now() + timeout
        DispatchQueue.global().asyncAfter(deadline: deadline) { if process.isRunning { process.terminate() } }
        // Read both pipes at the same time, a full stderr pipe would otherwise block the script
        var error = Data()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global().async {
            error = err.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        let output = out.fileHandleForReading.readDataToEndOfFile()
        group.wait()
        process.waitUntilExit()
        return Result(status: process.terminationStatus,
                      output: String(decoding: output, as: UTF8.self),
                      error: String(decoding: error, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
