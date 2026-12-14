import Foundation
import Combine

/// HomeKit through the Shortcuts app. Apple only offers the HomeKit framework to iPhone, iPad and
/// Catalyst apps with a special entitlement, but Shortcuts can control every Home accessory and
/// scene. Each tile runs a shortcut; an optional second shortcut returns the state as text.
struct HomeShortcutTile: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var shortcut: String
    var statusShortcut: String = ""
    var symbol: String = "lightbulb.fill"

    static let symbols = ["lightbulb.fill", "lamp.floor.fill", "lamp.desk.fill", "light.strip.2.fill", "blinds.vertical.closed",
                          "fan.fill", "thermometer.medium", "lock.fill", "door.garage.closed", "power", "tv.fill",
                          "hifispeaker.fill", "sparkles", "house.fill", "sensor.fill", "powerplug.fill"]
}

final class HomeShortcutsService: ObservableObject {
    @Published var tiles: [HomeShortcutTile] { didSet { save() } }
    @Published private(set) var statuses: [UUID: String] = [:]
    @Published private(set) var running: Set<UUID> = []
    @Published private(set) var available: [String] = []
    @Published private(set) var error: String?

    private var timer: Timer?
    private let key = "homeShortcutTiles"

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([HomeShortcutTile].self, from: data) {
            tiles = decoded
        } else {
            tiles = []
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(tiles) { UserDefaults.standard.set(data, forKey: key) }
    }

    /// Refreshes the states while the Smart Home tab is open.
    func start() {
        refreshStatuses()
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.refreshStatuses() }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// Names of all shortcuts, for the pickers in Settings.
    func loadAvailable() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Shell.run(executable: "/usr/bin/shortcuts", arguments: ["list"], timeout: 10)
            let names = result.output.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.sorted()
            DispatchQueue.main.async { self?.available = names }
        }
    }

    func run(_ tile: HomeShortcutTile) {
        guard !tile.shortcut.isEmpty, !running.contains(tile.id) else { return }
        running.insert(tile.id)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Self.runShortcut(tile.shortcut)
            DispatchQueue.main.async {
                guard let self else { return }
                self.running.remove(tile.id)
                if result.status != 0 {
                    self.error = result.error.isEmpty ? LF("“%@” failed.", tile.shortcut) : result.error
                } else {
                    self.error = nil
                    // Without a status shortcut, show what the action shortcut returned (if anything)
                    if tile.statusShortcut.isEmpty, !result.output.isEmpty { self.statuses[tile.id] = result.output }
                }
                self.refreshStatus(tile)
            }
        }
    }

    func refreshStatuses() {
        for tile in tiles { refreshStatus(tile) }
    }

    private func refreshStatus(_ tile: HomeShortcutTile) {
        guard !tile.statusShortcut.isEmpty else { return }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let result = Self.runShortcut(tile.statusShortcut)
            DispatchQueue.main.async {
                if result.status == 0 { self?.statuses[tile.id] = result.output }
            }
        }
    }

    /// Runs a shortcut and returns its output as text.
    private static func runShortcut(_ name: String) -> Shell.Result {
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("easynotch-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: output) }
        let result = Shell.run(executable: "/usr/bin/shortcuts",
                               arguments: ["run", name, "--output-path", output.path, "--output-type", "public.plain-text"],
                               timeout: 30)
        let text = (try? String(contentsOf: output, encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return Shell.Result(status: result.status, output: String(text.prefix(60)), error: result.error)
    }
}
