#if PERSONAL
import AppKit
import Network
import Combine

/// Personal integration, only in local builds (compiled with the PERSONAL flag, see Scripts/install-dev.sh):
/// status and control of my own game servers.
/// - Minecraft: status through the server list ping, start/stop/restart/backup through Crafty Controller.
/// - ARK: Survival Ascended: status, players, save and stop through RCON.
final class GameServerService: ObservableObject, @unchecked Sendable {
    struct Server: Identifiable, Codable, Equatable {
        enum Kind: String, Codable, CaseIterable, Identifiable {
            case minecraft, ark
            var id: String { rawValue }
            var title: String { self == .minecraft ? "Minecraft" : "ARK" }
            var defaultPort: Int { self == .minecraft ? 25565 : 27020 }
            var symbol: String { self == .minecraft ? "cube.fill" : "leaf.fill" }
        }

        var id = UUID()
        var name: String
        var kind: Kind
        var host: String
        var port: Int
        /// Crafty Controller server ID (Minecraft only).
        var craftyID: String = ""
    }

    struct Status: Equatable {
        var online: Bool
        var players: Int?
        var maxPlayers: Int?
        var playerNames: [String] = []
        var detail: String = ""
        var updated = Date()
    }

    @Published var servers: [Server] { didSet { save() } }
    @Published private(set) var statuses: [UUID: Status] = [:]
    @Published private(set) var busy: Set<UUID> = []
    @Published var craftyURL: String { didSet { UserDefaults.standard.set(craftyURL, forKey: "craftyURL") } }
    @Published private(set) var message: String?

    /// Called when a server goes offline or comes back.
    var onChange: ((Server, Bool) -> Void)?

    static let craftyTokenAccount = "crafty-token"
    static let rconPasswordAccount = "ark-rcon-password"

    private var timer: Timer?
    private lazy var session = URLSession(configuration: .ephemeral, delegate: SelfSignedTrust(), delegateQueue: nil)

    init() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: "gameServers"), let list = try? JSONDecoder().decode([Server].self, from: data) {
            servers = list
        } else {
            servers = []
        }
        craftyURL = defaults.string(forKey: "craftyURL") ?? ""
    }

    private func save() {
        if let data = try? JSONEncoder().encode(servers) { UserDefaults.standard.set(data, forKey: "gameServers") }
    }

    func start() {
        guard timer == nil else { return }
        refreshAll()
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.refreshAll() }
    }

    func refreshAll() {
        for server in servers { refresh(server) }
    }

    func refresh(_ server: Server) {
        Task {
            let status: Status
            switch server.kind {
            case .minecraft: status = await Self.pingMinecraft(server)
            case .ark: status = await Self.queryARK(server)
            }
            await MainActor.run {
                let before = self.statuses[server.id]?.online
                self.statuses[server.id] = status
                if let before, before != status.online { self.onChange?(server, status.online) }
            }
        }
    }

    func add(_ kind: Server.Kind) {
        // A new ARK server usually sits next to the last one: same host, next RCON port
        let last = servers.last { $0.kind == kind }
        let port = last.map { $0.port + 1 } ?? kind.defaultPort
        servers.append(Server(name: kind == .ark ? "Nightwish" : "Minecraft", kind: kind,
                              host: last?.host ?? "", port: port))
    }

    // MARK: Actions

    enum Action: String {
        case start = "start_server", stop = "stop_server", restart = "restart_server", backup = "backup_server"
        case saveWorld, arkStop

        var title: String {
            switch self {
            case .start: return "Start"
            case .stop, .arkStop: return "Stop"
            case .restart: return "Restart"
            case .backup: return "Backup"
            case .saveWorld: return "Save world"
            }
        }
    }

    func perform(_ action: Action, on server: Server) {
        busy.insert(server.id)
        Task {
            let result: String
            do {
                switch action {
                case .saveWorld:
                    result = try await Self.rcon(server, command: "SaveWorld")
                case .arkStop:
                    _ = try? await Self.rcon(server, command: "SaveWorld")
                    result = try await Self.rcon(server, command: "DoExit")
                default:
                    result = try await crafty(action, server)
                }
            } catch {
                result = error.localizedDescription
            }
            await MainActor.run {
                self.busy.remove(server.id)
                self.message = "\(server.name): \(result.isEmpty ? action.title : result)"
                DispatchQueue.main.asyncAfter(deadline: .now() + 6) { self.message = nil }
            }
            try? await Task.sleep(for: .seconds(3))
            self.refresh(server)
        }
    }

    private func crafty(_ action: Action, _ server: Server) async throws -> String {
        guard let base = URL(string: craftyURL.trimmingCharacters(in: .whitespaces)), !server.craftyID.isEmpty,
              let token = Keychain.read(Self.craftyTokenAccount), !token.isEmpty else {
            throw GameServerError.message("Set the Crafty URL, token and server ID in Settings.")
        }
        var request = URLRequest(url: base.appendingPathComponent("api/v2/servers/\(server.craftyID)/action/\(action.rawValue)"))
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await session.data(for: request)
        let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        if (response as? HTTPURLResponse)?.statusCode == 200, json?["status"] as? String == "ok" {
            return "\(action.title) ✓"
        }
        throw GameServerError.message((json?["error"] as? String) ?? (json?["error_data"] as? String)
                                      ?? "HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)")
    }

    // MARK: Minecraft server list ping

    private static func pingMinecraft(_ server: Server) async -> Status {
        let client = TCPClient(host: server.host, port: server.port)
        defer { client.close() }
        do {
            try await client.connect(timeout: 4)
            var handshake = Data()
            handshake.appendVarInt(0x00)
            handshake.appendVarInt(767)                     // 1.21.x; the server answers any version
            handshake.appendString(server.host)
            handshake.append(UInt8(server.port >> 8)); handshake.append(UInt8(server.port & 0xFF))
            handshake.appendVarInt(1)                       // next state: status
            var request = Data()
            request.appendPacket(handshake)
            request.appendPacket(Data([0x00]))
            try await client.send(request)

            let length = try await client.readVarInt()
            var payload = try await client.receive(exactly: length)
            _ = payload.readVarInt()                        // packet ID
            let jsonLength = payload.readVarInt()
            let jsonData = payload.prefix(jsonLength)
            let json = (try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any]) ?? [:]
            let players = json["players"] as? [String: Any]
            let names = (players?["sample"] as? [[String: Any]])?.compactMap { $0["name"] as? String } ?? []
            let version = (json["version"] as? [String: Any])?["name"] as? String ?? ""
            return Status(online: true, players: players?["online"] as? Int, maxPlayers: players?["max"] as? Int,
                          playerNames: names, detail: version)
        } catch {
            return Status(online: false, detail: error.localizedDescription)
        }
    }

    // MARK: ARK RCON

    private static func queryARK(_ server: Server) async -> Status {
        do {
            let list = try await rcon(server, command: "ListPlayers")
            let names = list.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty && !$0.lowercased().contains("no players") }
                .map { line -> String in
                    // "0. Name, 0002abc…"
                    var name = line
                    if let dot = name.firstIndex(of: "."), name[..<dot].allSatisfy(\.isNumber) {
                        name = String(name[name.index(after: dot)...]).trimmingCharacters(in: .whitespaces)
                    }
                    return name.components(separatedBy: ",").first ?? name
                }
            return Status(online: true, players: names.count, playerNames: names)
        } catch GameServerError.authentication {
            return Status(online: true, detail: "RCON password wrong")
        } catch {
            return Status(online: false, detail: error.localizedDescription)
        }
    }

    /// Source RCON: authenticate, run one command, return its output.
    static func rcon(_ server: Server, command: String) async throws -> String {
        guard let password = Keychain.read(rconPasswordAccount), !password.isEmpty else {
            throw GameServerError.message("Set the ARK admin password in Settings.")
        }
        let client = TCPClient(host: server.host, port: server.port)
        defer { client.close() }
        try await client.connect(timeout: 4)

        try await client.send(rconPacket(id: 1, type: 3, body: password))
        var authenticated = false
        for _ in 0..<2 {
            let (id, type, _) = try await readRCON(client)
            if type == 2 {
                guard id != -1 else { throw GameServerError.authentication }
                authenticated = true
                break
            }
        }
        guard authenticated else { throw GameServerError.authentication }

        try await client.send(rconPacket(id: 2, type: 2, body: command))
        let (_, _, body) = try await readRCON(client)
        return body.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func rconPacket(id: Int32, type: Int32, body: String) -> Data {
        var data = Data()
        let bodyData = Data(body.utf8)
        data.appendInt32LE(Int32(10 + bodyData.count))
        data.appendInt32LE(id)
        data.appendInt32LE(type)
        data.append(bodyData)
        data.append(contentsOf: [0, 0])
        return data
    }

    private static func readRCON(_ client: TCPClient) async throws -> (Int32, Int32, String) {
        let sizeData = try await client.receive(exactly: 4)
        let size = Int(sizeData.int32LE(at: 0))
        guard size >= 10, size < 1_000_000 else { throw GameServerError.message("Invalid RCON reply") }
        let packet = try await client.receive(exactly: size)
        let id = packet.int32LE(at: 0)
        let type = packet.int32LE(at: 4)
        let body = String(decoding: packet.dropFirst(8).prefix(size - 10), as: UTF8.self)
        return (id, type, body)
    }
}

enum GameServerError: LocalizedError {
    case message(String), authentication, timeout, closed
    var errorDescription: String? {
        switch self {
        case .message(let text): return text
        case .authentication: return "RCON password wrong"
        case .timeout: return "Timed out"
        case .closed: return "Connection closed"
        }
    }
}

/// Crafty Controller uses a self-signed certificate by default.
private final class SelfSignedTrust: NSObject, URLSessionDelegate {
    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge) async
        -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           let trust = challenge.protectionSpace.serverTrust {
            return (.useCredential, URLCredential(trust: trust))
        }
        return (.performDefaultHandling, nil)
    }
}

// MARK: - TCP

/// Minimal async TCP client on Network.framework. The connection is cancelled after `lifetime`
/// seconds, which ends any read that is still waiting.
final class TCPClient: @unchecked Sendable {
    private let connection: NWConnection
    private var buffer = Data()

    init(host: String, port: Int, lifetime: TimeInterval = 8) {
        connection = NWConnection(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: UInt16(clamping: port)) ?? 80,
                                  using: .tcp)
        DispatchQueue.global().asyncAfter(deadline: .now() + lifetime) { [connection] in connection.cancel() }
    }

    func connect(timeout: TimeInterval) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let once = ResumeOnce(continuation)
            let finish: @Sendable (Result<Void, Error>) -> Void = { once.resume($0) }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready: finish(.success(()))
                case .failed(let error), .waiting(let error): finish(.failure(error))
                case .cancelled: finish(.failure(GameServerError.closed))
                default: break
                }
            }
            connection.start(queue: .global())
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { finish(.failure(GameServerError.timeout)) }
        }
    }

    func send(_ data: Data) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: data, completion: .contentProcessed { error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            })
        }
    }

    func receive(exactly count: Int) async throws -> Data {
        while buffer.count < count {
            let chunk = try await receiveChunk()
            buffer.append(chunk)
        }
        let result = buffer.prefix(count)
        buffer.removeFirst(count)
        return Data(result)
    }

    func readVarInt() async throws -> Int {
        var value = 0, shift = 0
        while true {
            let byte = try await receive(exactly: 1)[0]
            value |= Int(byte & 0x7F) << shift
            if byte & 0x80 == 0 { return value }
            shift += 7
            if shift > 35 { throw GameServerError.message("Invalid reply") }
        }
    }

    private func receiveChunk() async throws -> Data {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, Error>) in
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, isComplete, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let data, !data.isEmpty {
                    continuation.resume(returning: data)
                } else if isComplete {
                    continuation.resume(throwing: GameServerError.closed)
                } else {
                    continuation.resume(returning: Data())
                }
            }
        }
    }

    func close() { connection.cancel() }
}

/// Resumes a continuation only the first time (connection state and timeout race).
private final class ResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Error>?

    init(_ continuation: CheckedContinuation<Void, Error>) { self.continuation = continuation }

    func resume(_ result: Result<Void, Error>) {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume(with: result)
    }
}

private extension Data {
    mutating func appendVarInt(_ value: Int) {
        var v = UInt32(truncatingIfNeeded: value)
        repeat {
            var byte = UInt8(v & 0x7F)
            v >>= 7
            if v != 0 { byte |= 0x80 }
            append(byte)
        } while v != 0
    }

    mutating func appendString(_ string: String) {
        let bytes = Data(string.utf8)
        appendVarInt(bytes.count)
        append(bytes)
    }

    mutating func appendPacket(_ payload: Data) {
        appendVarInt(payload.count)
        append(payload)
    }

    mutating func appendInt32LE(_ value: Int32) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }

    func int32LE(at offset: Int) -> Int32 {
        let start = startIndex + offset
        let bytes = self[start..<start + 4]
        return bytes.enumerated().reduce(Int32(0)) { $0 | Int32($1.element) << Int32($1.offset * 8) }
    }

    /// Reads a VarInt from the front and removes it.
    mutating func readVarInt() -> Int {
        var value = 0, shift = 0
        while let byte = first {
            removeFirst()
            value |= Int(byte & 0x7F) << shift
            if byte & 0x80 == 0 { break }
            shift += 7
        }
        return value
    }
}
#endif
