import Foundation
import Combine

/// Battery levels of connected Bluetooth devices: AirPods and headphones (left, right, case)
/// from the Bluetooth system report, keyboards, mice and trackpads from the I/O registry.
final class DeviceBatteryService: ObservableObject {
    struct Device: Identifiable, Equatable {
        var id: String { name }
        let name: String
        let symbol: String
        /// Labeled levels, e.g. [("L", 80), ("R", 75), ("Case", 40)] or [("", 64)].
        let levels: [Level]

        struct Level: Equatable, Hashable {
            let label: String
            let percent: Int
        }
    }

    @Published private(set) var devices: [Device] = []
    @Published private(set) var isLoading = false

    private var timer: Timer?
    private var lastUpdate = Date.distantPast

    func start() {
        if Date().timeIntervalSince(lastUpdate) > 20 { refresh() }
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.refresh() }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func refresh() {
        guard !isLoading else { return }
        isLoading = true
        lastUpdate = Date()
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var found = Self.bluetoothAudio()
            for device in Self.registryDevices() where !found.contains(where: { $0.name == device.name }) {
                found.append(device)
            }
            let sorted = found.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            DispatchQueue.main.async {
                self?.isLoading = false
                if self?.devices != sorted { self?.devices = sorted }
            }
        }
    }

    // MARK: Sources

    /// Keyboards, mice and trackpads report `BatteryPercent` in the I/O registry.
    private static func registryDevices() -> [Device] {
        let result = Shell.run(executable: "/usr/sbin/ioreg", arguments: ["-r", "-a", "-k", "BatteryPercent"], timeout: 5)
        guard let data = result.output.data(using: .utf8),
              let entries = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [[String: Any]]
        else { return [] }
        return entries.compactMap { entry in
            guard let percent = entry["BatteryPercent"] as? Int,
                  let name = entry["Product"] as? String, !name.isEmpty else { return nil }
            return Device(name: name, symbol: symbol(for: name), levels: [.init(label: "", percent: percent)])
        }
    }

    /// AirPods, Beats and other headphones: left, right, case or a single level.
    private static func bluetoothAudio() -> [Device] {
        let result = Shell.run(executable: "/usr/sbin/system_profiler", arguments: ["SPBluetoothDataType", "-json"], timeout: 15)
        guard let data = result.output.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sections = json["SPBluetoothDataType"] as? [[String: Any]] else { return [] }
        var devices: [Device] = []
        for section in sections {
            for group in section["device_connected"] as? [[String: Any]] ?? [] {
                for (name, value) in group {
                    guard let info = value as? [String: Any] else { continue }
                    var levels: [Device.Level] = []
                    for (key, label) in [("device_batteryLevelLeft", "L"), ("device_batteryLevelRight", "R"),
                                         ("device_batteryLevelCase", L("Case")), ("device_batteryLevelMain", "")] {
                        if let text = info[key] as? String, let percent = Int(text.filter(\.isNumber)) {
                            levels.append(.init(label: label, percent: percent))
                        }
                    }
                    guard !levels.isEmpty else { continue }
                    let type = (info["device_minorType"] as? String ?? "") + " " + name
                    devices.append(Device(name: name, symbol: symbol(for: type), levels: levels))
                }
            }
        }
        return devices
    }

    private static func symbol(for text: String) -> String {
        let lower = text.lowercased()
        if lower.contains("airpods max") { return "airpodsmax" }
        if lower.contains("airpods pro") { return "airpodspro" }
        if lower.contains("airpods") { return "airpods" }
        if lower.contains("beats") || lower.contains("headphone") || lower.contains("kopfhörer") { return "headphones" }
        if lower.contains("keyboard") || lower.contains("tastatur") { return "keyboard" }
        if lower.contains("trackpad") { return "rectangle.and.hand.point.up.left" }
        if lower.contains("mouse") || lower.contains("maus") { return "computermouse" }
        if lower.contains("pencil") { return "applepencil" }
        if lower.contains("controller") || lower.contains("gamepad") { return "gamecontroller" }
        return "dot.radiowaves.left.and.right"
    }
}
