import AppKit
import Combine

/// A few Home Assistant entities in the notch: lights and switches to toggle,
/// covers (blinds) to open/close, scenes/scripts to run and camera snapshots.
/// Uses the REST API with a long-lived access token (stored in the keychain).
final class HomeAssistantService: ObservableObject {
    struct Entity: Identifiable, Equatable {
        let id: String
        var name: String
        var state: String
        var unit: String?

        var domain: String { String(id.split(separator: ".").first ?? "") }
        var isOn: Bool { ["on", "open", "opening", "playing", "home", "unlocked"].contains(state) }

        var symbol: String {
            switch domain {
            case "light": return isOn ? "lightbulb.fill" : "lightbulb"
            case "switch", "input_boolean": return "power"
            case "fan": return "fan.fill"
            case "cover": return isOn ? "blinds.vertical.open" : "blinds.vertical.closed"
            case "lock": return isOn ? "lock.open.fill" : "lock.fill"
            case "scene": return "sparkles"
            case "script", "automation": return "play.circle.fill"
            case "button", "input_button": return "button.programmable"
            case "camera": return "video.fill"
            case "climate": return "thermometer.medium"
            case "media_player": return "hifispeaker.fill"
            case "sensor", "binary_sensor": return "gauge.with.dots.needle.50percent"
            default: return "house.fill"
            }
        }

        var isToggleable: Bool {
            ["light", "switch", "input_boolean", "fan", "automation", "media_player", "lock"].contains(domain)
        }
    }

    static let tokenAccount = "home-assistant-token"

    @Published private(set) var entities: [Entity] = []
    @Published private(set) var snapshots: [String: NSImage] = [:]
    @Published private(set) var error: String?

    private var timer: Timer?

    // MARK: Alerts

    typealias AlertRule = AlertRules.Rule

    /// Called with a camera picture when an alert sensor triggers.
    var onAlert: ((CameraAlert) -> Void)?
    private var alertTimer: Timer?
    private var alertStates: [String: String] = [:]
    private var lastAlert: [String: Date] = [:]

    static func parseAlertRules(_ text: String) -> [AlertRule] { AlertRules.parse(text) }

    static func isTrigger(entity: String, old: String?, new: String) -> Bool {
        AlertRules.isTrigger(entity: entity, old: old, new: new)
    }

    /// Polls the alert sensors every few seconds, also while the panel is closed.
    func startAlerts() {
        let rules = Self.parseAlertRules(AppSettings.shared.homeAssistantAlerts)
        guard isConfigured, !rules.isEmpty else { stopAlerts(); return }
        guard alertTimer == nil else { return }
        pollAlerts()
        alertTimer = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in self?.pollAlerts() }
    }

    func stopAlerts() {
        alertTimer?.invalidate()
        alertTimer = nil
        alertStates = [:]
    }

    private func pollAlerts() {
        let rules = Self.parseAlertRules(AppSettings.shared.homeAssistantAlerts)
        Task { [weak self] in
            guard let self else { return }
            for rule in rules {
                guard let json = try? await self.get("/api/states/\(rule.sensor)") else { continue }
                let state = json["state"] as? String ?? ""
                let name = (json["attributes"] as? [String: Any])?["friendly_name"] as? String ?? rule.sensor
                let old = await MainActor.run { () -> String? in
                    let previous = self.alertStates[rule.sensor]
                    self.alertStates[rule.sensor] = state
                    return previous
                }
                guard Self.isTrigger(entity: rule.sensor, old: old, new: state) else { continue }
                // At most one alert per sensor every 30 seconds
                let recent = await MainActor.run { () -> Bool in
                    if let last = self.lastAlert[rule.sensor], Date().timeIntervalSince(last) < 30 { return true }
                    self.lastAlert[rule.sensor] = Date()
                    return false
                }
                if recent { continue }
                var image: NSImage?
                if let camera = rule.camera {
                    image = try? await self.image("/api/camera_proxy/\(camera)")
                }
                let time = Date().formatted(date: .omitted, time: .shortened)
                let alert = CameraAlert(title: name, subtitle: time, image: image)
                await MainActor.run { self.onAlert?(alert) }
            }
        }
    }

    var isConfigured: Bool {
        !AppSettings.shared.homeAssistantURL.isEmpty && !(Keychain.read(Self.tokenAccount) ?? "").isEmpty
    }

    private var entityIDs: [String] {
        AppSettings.shared.homeAssistantEntities
            .split(whereSeparator: { $0 == "," || $0 == "\n" || $0 == " " })
            .map { String($0).trimmingCharacters(in: .whitespaces) }
            .filter { $0.contains(".") }
    }

    /// Polls while the Smart tab is visible.
    func start() {
        guard timer == nil else { return }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in self?.refresh() }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func refresh() {
        guard isConfigured else { return }
        let ids = entityIDs
        Task { [weak self] in
            guard let self else { return }
            var loaded: [Entity] = []
            var snapshots: [String: NSImage] = [:]
            var lastError: String?
            for id in ids {
                do {
                    let json = try await self.get("/api/states/\(id)")
                    let attributes = json["attributes"] as? [String: Any] ?? [:]
                    loaded.append(Entity(id: id,
                                         name: attributes["friendly_name"] as? String ?? id,
                                         state: json["state"] as? String ?? "unknown",
                                         unit: attributes["unit_of_measurement"] as? String))
                    if id.hasPrefix("camera."), let image = try? await self.image("/api/camera_proxy/\(id)") {
                        snapshots[id] = image
                    }
                } catch {
                    lastError = error.localizedDescription
                }
            }
            await self.apply(loaded, snapshots, lastError)
        }
    }

    @MainActor private func apply(_ loaded: [Entity], _ newSnapshots: [String: NSImage], _ lastError: String?) {
        entities = loaded
        snapshots.merge(newSnapshots) { _, new in new }
        error = lastError
    }

    /// Default action for a tile: toggle, run or press.
    func activate(_ entity: Entity) {
        switch entity.domain {
        case "cover": call(entity, service: entity.isOn ? "close_cover" : "open_cover")
        case "scene", "script": call(entity, service: "turn_on")
        case "button", "input_button": call(entity, service: "press")
        case "lock": call(entity, service: entity.isOn ? "lock" : "unlock")
        default: if entity.isToggleable { call(entity, service: "toggle") }
        }
    }

    func cover(_ entity: Entity, _ service: String) {
        call(entity, service: service)
    }

    /// One call for several covers (Home Assistant accepts a list of entity IDs).
    func coverAll(_ covers: [Entity], _ service: String) {
        let ids = covers.map(\.id)
        Task { [weak self] in
            guard let self else { return }
            do {
                _ = try await self.post("/api/services/cover/\(service)", body: ["entity_id": ids])
                try? await Task.sleep(nanoseconds: 800_000_000)
                await MainActor.run { self.refresh() }
            } catch {
                await MainActor.run { self.error = error.localizedDescription }
            }
        }
    }

    private func call(_ entity: Entity, service: String) {
        Task { [weak self] in
            guard let self else { return }
            do {
                _ = try await self.post("/api/services/\(entity.domain)/\(service)", body: ["entity_id": entity.id])
                try? await Task.sleep(nanoseconds: 600_000_000)
                await MainActor.run { self.refresh() }
            } catch {
                await MainActor.run { self.error = error.localizedDescription }
            }
        }
    }

    // MARK: HTTP

    private func makeRequest(_ path: String) throws -> URLRequest {
        let base = AppSettings.shared.homeAssistantURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard let url = URL(string: base + path), let token = Keychain.read(Self.tokenAccount) else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return request
    }

    private func get(_ path: String) async throws -> [String: Any] {
        let (data, response) = try await URLSession.shared.data(for: try makeRequest(path))
        try check(response)
        return (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }

    private func post(_ path: String, body: [String: Any]) async throws -> Data {
        var request = try makeRequest(path)
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: request)
        try check(response)
        return data
    }

    private func image(_ path: String) async throws -> NSImage? {
        let (data, response) = try await URLSession.shared.data(for: try makeRequest(path))
        try check(response)
        return NSImage(data: data)
    }

    private func check(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { return }
        if http.statusCode == 401 { throw NSError(domain: "HomeAssistant", code: 401,
                                                  userInfo: [NSLocalizedDescriptionKey: L("Home Assistant rejected the token.")]) }
        if !(200..<300).contains(http.statusCode) {
            throw NSError(domain: "HomeAssistant", code: http.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: "Home Assistant: HTTP \(http.statusCode)"])
        }
    }
}
