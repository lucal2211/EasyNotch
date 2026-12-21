import AppKit
import Combine
import Network

/// Talks to the EasyNotch Home add-on (see Addons/HomeKitHelper), which reads HomeKit for us.
/// Keeps one subscribed connection: the helper pushes a new snapshot whenever something changes
/// and an event when a motion, contact, occupancy or leak sensor triggers.
final class HomeKitService: ObservableObject {
    enum State: Equatable {
        case notInstalled, starting, connected, needsPermission, failed(String)
    }

    @Published private(set) var state: State = .notInstalled
    @Published private(set) var snapshot: HKSnapshot?
    /// Characteristic writes waiting for confirmation, for spinners on the tiles.
    @Published private(set) var pending: Set<String> = []
    @Published private(set) var error: String?

    /// Sensor events (shown as hints in the closed notch).
    var onEvent: ((HKEvent) -> Void)?

    private var connection: NWConnection?
    private var info: HKHelperInfo?
    private var buffer = Data()
    private var nextID = 1
    private var callbacks: [Int: (Bool, String?) -> Void] = [:]
    private var retryWork: DispatchWorkItem?
    private var launchAttempts = 0
    private let decoder = JSONDecoder()
    private let encoder = JSONEncoder()

    // MARK: Lifecycle

    func start() {
        guard connection == nil, retryWork == nil else { return }
        guard AddonManager.isInstalled(.homeKit) else {
            state = .notInstalled
            return
        }
        connect()
    }

    func stop() {
        retryWork?.cancel()
        retryWork = nil
        connection?.cancel()
        connection = nil
        if state == .connected { state = .starting }
    }

    private func connect() {
        retryWork?.cancel()
        retryWork = nil
        guard let info = readInfo(), Self.isRunning(pid: info.pid) else {
            launchHelperAndRetry()
            return
        }
        self.info = info
        state = .starting
        let connection = NWConnection(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: info.port)!, using: .tcp)
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            guard let self, connection === self.connection else { return }
            switch state {
            case .ready:
                self.launchAttempts = 0
                self.send(.subscribe)
                self.receive()
            case .failed(let error):
                self.connectionLost(error.localizedDescription)
            case .cancelled:
                break
            default:
                break
            }
        }
        self.connection = connection
        connection.start(queue: .main)
    }

    private func connectionLost(_ reason: String) {
        connection?.cancel()
        connection = nil
        state = .starting
        scheduleRetry(after: 3)
        log.debug("HomeKit helper connection lost: \(reason, privacy: .public)")
    }

    private func scheduleRetry(after delay: TimeInterval) {
        retryWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.retryWork = nil
            self?.connect()
        }
        retryWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func launchHelperAndRetry() {
        launchAttempts += 1
        guard launchAttempts <= 5 else {
            state = .failed(L("EasyNotch Home doesn't start. Reinstall it under Settings → Smart Home."))
            return
        }
        state = .starting
        AddonManager.launch(.homeKit)
        scheduleRetry(after: 1.5)
    }

    private func readInfo() -> HKHelperInfo? {
        guard let data = try? Data(contentsOf: HomeKitProtocol.infoFile) else { return nil }
        return try? decoder.decode(HKHelperInfo.self, from: data)
    }

    private static func isRunning(pid: Int32) -> Bool {
        pid > 0 && kill(pid, 0) == 0
    }

    // MARK: Wire

    private func receive() {
        connection?.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, done, error in
            guard let self else { return }
            if let data { self.buffer.append(data) }
            while let newline = self.buffer.firstIndex(of: 0x0A) {
                let line = self.buffer[self.buffer.startIndex..<newline]
                self.buffer.removeSubrange(self.buffer.startIndex...newline)
                if let message = try? self.decoder.decode(HKMessage.self, from: Data(line)) { self.handle(message) }
            }
            if done || error != nil {
                self.connectionLost(error?.localizedDescription ?? "closed")
            } else {
                self.receive()
            }
        }
    }

    private func handle(_ message: HKMessage) {
        switch message.type {
        case .snapshot:
            guard let snapshot = message.snapshot else { return }
            if self.snapshot != snapshot { self.snapshot = snapshot }
            state = snapshot.authorization == "denied" ? .needsPermission : .connected
        case .event:
            if let event = message.event { onEvent?(event) }
        case .result:
            if let id = message.id, let callback = callbacks.removeValue(forKey: id) {
                callback(message.ok ?? false, message.error)
            }
        }
    }

    @discardableResult
    private func send(_ cmd: HKRequest.Command, target: String? = nil, value: Double? = nil,
                      completion: ((Bool, String?) -> Void)? = nil) -> Bool {
        guard let connection, let info else { return false }
        let id = nextID
        nextID += 1
        if let completion { callbacks[id] = completion }
        let request = HKRequest(token: info.token, id: id, cmd: cmd, target: target, value: value)
        guard var data = try? encoder.encode(request) else { return false }
        data.append(0x0A)
        connection.send(content: data, completion: .contentProcessed { _ in })
        return true
    }

    // MARK: Commands

    func set(_ value: HKValue, to newValue: Double) {
        pending.insert(value.id)
        let sent = send(.write, target: value.id, value: newValue) { [weak self] ok, error in
            self?.pending.remove(value.id)
            self?.error = ok ? nil : (error ?? L("HomeKit didn't accept the change."))
        }
        if !sent { pending.remove(value.id) }
    }

    func toggle(_ service: HKService) {
        guard let power = service.value("power") ?? service.value("active") else {
            if let target = service.value("targetPosition") {
                set(target, to: (service.value("position")?.value ?? 0) > 50 ? 0 : 100)
            } else if let lock = service.value("targetLock") {
                set(lock, to: (lock.value ?? 1) == 1 ? 0 : 1)
            } else if let door = service.value("targetDoor") {
                set(door, to: (door.value ?? 1) == 1 ? 0 : 1)
            }
            return
        }
        set(power, to: (power.value ?? 0) != 0 ? 0 : 1)
    }

    func run(_ scene: HKScene) {
        pending.insert(scene.id)
        send(.scene, target: scene.id) { [weak self] ok, error in
            self?.pending.remove(scene.id)
            self?.error = ok ? nil : (error ?? L("The scene couldn't run."))
        }
    }

    // MARK: Model helpers

    /// The home to show: the primary one, or the first.
    var home: HKHome? {
        snapshot?.homes.first(where: \.isPrimary) ?? snapshot?.homes.first
    }

    /// Accessories the user picked as favourites (all, if none are picked).
    func visibleAccessories(favorites: [String]) -> [HKAccessory] {
        guard let home else { return [] }
        let controllable = home.accessories.filter { $0.services.contains(where: \.isControllable) || $0.services.contains(where: \.isReading) }
        guard !favorites.isEmpty else { return controllable }
        return favorites.compactMap { id in controllable.first { $0.id == id } }
    }
}

extension HKService {
    var isControllable: Bool {
        ["light", "switch", "outlet", "fan", "blind", "lock", "garage", "thermostat", "climate", "airPurifier"].contains(kind)
    }

    var isReading: Bool {
        ["temperature", "humidity", "motion", "contact", "occupancy", "leak"].contains(kind)
    }

    var isOn: Bool {
        if let power = value("power") ?? value("active") { return (power.value ?? 0) != 0 }
        if let position = value("position") { return (position.value ?? 0) > 0 }
        if let lock = value("lock") { return (lock.value ?? 1) == 0 }       // 0 = unsecured
        if let door = value("door") { return (door.value ?? 1) != 1 }       // 1 = closed
        if let motion = value("motion") ?? value("occupancy") ?? value("leak") { return (motion.value ?? 0) != 0 }
        if let contact = value("contact") { return (contact.value ?? 0) != 0 }  // 1 = open
        return false
    }

    var symbol: String {
        switch kind {
        case "light": return isOn ? "lightbulb.fill" : "lightbulb"
        case "switch": return "lightswitch.on"
        case "outlet": return isOn ? "poweroutlet.type.f.fill" : "poweroutlet.type.f"
        case "fan", "airPurifier": return "fan.fill"
        case "blind": return isOn ? "blinds.vertical.open" : "blinds.vertical.closed"
        case "lock": return isOn ? "lock.open.fill" : "lock.fill"
        case "garage": return isOn ? "door.garage.open" : "door.garage.closed"
        case "thermostat", "climate", "temperature": return "thermometer.medium"
        case "humidity": return "humidity.fill"
        case "motion": return "figure.walk.motion"
        case "occupancy": return "person.fill"
        case "contact": return isOn ? "door.left.hand.open" : "door.left.hand.closed"
        case "leak": return "drop.fill"
        default: return "house.fill"
        }
    }

    /// Short state text for the tile.
    var stateText: String {
        if let temperature = value("temperature")?.value, ["temperature", "thermostat", "climate"].contains(kind) {
            let target = value("targetTemperature")?.value
            return target.map { String(format: "%.1f° → %.1f°", temperature, $0) } ?? String(format: "%.1f °C", temperature)
        }
        if kind == "humidity", let humidity = value("humidity")?.value { return String(format: "%.0f %%", humidity) }
        if let position = value("position")?.value { return String(format: "%.0f %%", position) }
        if kind == "light", isOn, let brightness = value("brightness")?.value { return String(format: "%.0f %%", brightness) }
        switch kind {
        case "motion", "occupancy": return isOn ? L("Detected") : L("Clear")
        case "contact": return isOn ? L("Open") : L("Closed")
        case "leak": return isOn ? L("Leak!") : L("Dry")
        case "lock": return isOn ? L("Unlocked") : L("Locked")
        case "garage": return isOn ? L("Open") : L("Closed")
        default: return isOn ? L("On") : L("Off")
        }
    }
}
