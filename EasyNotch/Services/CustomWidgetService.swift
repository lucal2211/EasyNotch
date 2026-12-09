import Foundation
import Combine

/// User-defined tiles: the first line of a shell command's output, or whether a URL is reachable.
/// Handy for server status, a build, a temperature from a script …
struct CustomWidget: Identifiable, Codable, Equatable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case command, url
        var id: String { rawValue }
        var title: String { self == .command ? L("Shell command") : L("Website / server") }
    }

    var id = UUID()
    var name: String
    var kind: Kind
    var value: String
    var interval: Double = 60
    var symbol: String = "square.grid.2x2"
}

final class CustomWidgetService: ObservableObject {
    struct Result: Equatable {
        var text: String
        var ok: Bool
        var updated: Date
    }

    @Published var widgets: [CustomWidget] {
        didSet { save() }
    }
    @Published private(set) var results: [UUID: Result] = [:]

    private var timer: Timer?
    private var lastRun: [UUID: Date] = [:]
    private var running: Set<UUID> = []
    private let key = "customWidgets"

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([CustomWidget].self, from: data) {
            widgets = decoded
        } else {
            widgets = []
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(widgets) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    func start() {
        guard timer == nil else { return }
        tick()
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.tick() }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func refreshAll() {
        lastRun.removeAll()
        tick()
    }

    private func tick() {
        let now = Date()
        for widget in widgets where !running.contains(widget.id) {
            if let last = lastRun[widget.id], now.timeIntervalSince(last) < max(5, widget.interval) { continue }
            lastRun[widget.id] = now
            running.insert(widget.id)
            Task { [weak self] in
                let result = widget.kind == .command ? await Self.runCommand(widget.value) : await Self.check(widget.value)
                await self?.store(result, for: widget.id)
            }
        }
    }

    @MainActor private func store(_ result: Result, for id: UUID) {
        results[id] = result
        running.remove(id)
    }

    private static func runCommand(_ command: String) async -> Result {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/bin/zsh")
                process.arguments = ["-lc", command]
                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = pipe
                do { try process.run() } catch {
                    continuation.resume(returning: Result(text: error.localizedDescription, ok: false, updated: Date()))
                    return
                }
                // Give up after 10 s
                let deadline = DispatchTime.now() + 10
                DispatchQueue.global().asyncAfter(deadline: deadline) { if process.isRunning { process.terminate() } }
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                let output = String(decoding: data, as: UTF8.self)
                    .split(separator: "\n").first.map(String.init)?
                    .trimmingCharacters(in: .whitespaces) ?? ""
                continuation.resume(returning: Result(text: output.isEmpty ? "–" : String(output.prefix(60)),
                                                      ok: process.terminationStatus == 0, updated: Date()))
            }
        }
    }

    private static func check(_ address: String) async -> Result {
        let string = address.contains("://") ? address : "https://\(address)"
        guard let url = URL(string: string) else {
            return Result(text: L("Invalid address"), ok: false, updated: Date())
        }
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        request.timeoutInterval = 6
        let start = Date()
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let ok = (200..<400).contains(status)
            return Result(text: ok ? LF("Online · %d ms", ms) : "HTTP \(status)", ok: ok, updated: Date())
        } catch {
            return Result(text: L("Offline"), ok: false, updated: Date())
        }
    }
}
