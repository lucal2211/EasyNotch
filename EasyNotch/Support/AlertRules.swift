import Foundation

/// Home Assistant camera alerts: which sensor pops up which camera.
enum AlertRules {
    /// A sensor that shows a camera picture in the notch when it turns on.
    struct Rule: Equatable {
        var sensor: String
        var camera: String?
    }

    /// Parses lines like "binary_sensor.door > camera.terrace" (the camera part is optional).
    static func parse(_ text: String) -> [Rule] {
        text.split(whereSeparator: { $0 == "\n" || $0 == "," }).compactMap { line in
            let parts = line.split(separator: ">").map { $0.trimmingCharacters(in: .whitespaces) }
            guard let sensor = parts.first, sensor.contains("."), !sensor.contains(" ") else { return nil }
            let camera = parts.count > 1 && parts[1].hasPrefix("camera.") ? parts[1] : nil
            return Rule(sensor: sensor, camera: camera)
        }
    }

    /// Turns a state change into "should alert": binary sensors when they turn on,
    /// event entities (doorbells) whenever their timestamp changes.
    static func isTrigger(entity: String, old: String?, new: String) -> Bool {
        guard let old, old != new, new != "unavailable", new != "unknown" else { return false }
        if entity.hasPrefix("event.") { return true }
        return ["on", "open", "detected", "home"].contains(new)
    }
}
