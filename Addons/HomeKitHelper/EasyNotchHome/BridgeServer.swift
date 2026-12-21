import Foundation
import Network

/// Local JSON-lines server for EasyNotch. Listens on 127.0.0.1 only; the port and a random token
/// are written to ~/Library/Application Support/EasyNotch/home-helper.json (readable by the user only).
final class BridgeServer {
    private let bridge: HomeBridge
    private var listener: NWListener?
    private var clients: [ObjectIdentifier: Client] = [:]
    private let token = UUID().uuidString + UUID().uuidString
    private let encoder = JSONEncoder()

    init(bridge: HomeBridge) {
        self.bridge = bridge
    }

    func start() {
        do {
            let parameters = NWParameters.tcp
            parameters.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: .any)
            parameters.acceptLocalOnly = true
            let listener = try NWListener(using: parameters)
            listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
            listener.stateUpdateHandler = { [weak self] state in
                if case .ready = state, let port = self?.listener?.port?.rawValue { self?.writeInfo(port: port) }
                if case .failed = state { exit(1) }   // launchd/EasyNotch restarts the helper
            }
            listener.start(queue: .main)
            self.listener = listener
        } catch {
            NSLog("EasyNotch Home: listener failed: \(error)")
            exit(1)
        }
    }

    func stop() {
        listener?.cancel()
        try? FileManager.default.removeItem(at: HomeKitProtocol.infoFile)
    }

    private func writeInfo(port: UInt16) {
        let info = HKHelperInfo(port: port, token: token, version: HomeKitProtocol.version, pid: getpid())
        let directory = HomeKitProtocol.supportDirectory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let data = try? encoder.encode(info) else { return }
        let url = HomeKitProtocol.infoFile
        FileManager.default.createFile(atPath: url.path, contents: data, attributes: [.posixPermissions: 0o600])
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    // MARK: Clients

    private final class Client {
        let connection: NWConnection
        var buffer = Data()
        var subscribed = false
        init(_ connection: NWConnection) { self.connection = connection }
    }

    private func accept(_ connection: NWConnection) {
        let client = Client(connection)
        clients[ObjectIdentifier(client)] = client
        connection.stateUpdateHandler = { [weak self, weak client] state in
            switch state {
            case .failed, .cancelled:
                if let client { self?.clients.removeValue(forKey: ObjectIdentifier(client)) }
            default: break
            }
        }
        connection.start(queue: .main)
        receive(client)
    }

    private func receive(_ client: Client) {
        client.connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self, weak client] data, _, done, error in
            guard let self, let client else { return }
            if let data { client.buffer.append(data) }
            while let newline = client.buffer.firstIndex(of: 0x0A) {
                let line = client.buffer[client.buffer.startIndex..<newline]
                client.buffer.removeSubrange(client.buffer.startIndex...newline)
                self.handle(Data(line), from: client)
            }
            if client.buffer.count > 1_000_000 { client.connection.cancel(); return }
            if done || error != nil {
                client.connection.cancel()
            } else {
                self.receive(client)
            }
        }
    }

    private func handle(_ line: Data, from client: Client) {
        guard let request = try? JSONDecoder().decode(HKRequest.self, from: line) else { return }
        guard request.token == token else {
            send(HKMessage(type: .result, id: request.id, ok: false, error: HelperError.unauthorized.localizedDescription), to: client)
            client.connection.cancel()
            return
        }
        let reply: (Error?) -> Void = { [weak self, weak client] error in
            guard let self, let client else { return }
            self.send(HKMessage(type: .result, id: request.id, ok: error == nil, error: error?.localizedDescription), to: client)
        }
        switch request.cmd {
        case .snapshot:
            send(HKMessage(type: .snapshot, snapshot: bridge.snapshot(), id: request.id), to: client)
        case .subscribe:
            client.subscribed = true
            send(HKMessage(type: .snapshot, snapshot: bridge.snapshot(), id: request.id), to: client)
        case .write:
            guard let target = request.target, let value = request.value else { reply(HelperError.notFound); return }
            bridge.write(characteristicID: target, value: value, completion: reply)
        case .scene:
            guard let target = request.target else { reply(HelperError.notFound); return }
            bridge.runScene(target, completion: reply)
        case .identify:
            guard let target = request.target else { reply(HelperError.notFound); return }
            bridge.identify(target, completion: reply)
        }
    }

    func broadcastSnapshot() {
        let message = HKMessage(type: .snapshot, snapshot: bridge.snapshot())
        for client in clients.values where client.subscribed { send(message, to: client) }
    }

    func broadcast(_ event: HKEvent) {
        let message = HKMessage(type: .event, event: event)
        for client in clients.values where client.subscribed { send(message, to: client) }
    }

    private func send(_ message: HKMessage, to client: Client) {
        guard var data = try? encoder.encode(message) else { return }
        data.append(0x0A)
        client.connection.send(content: data, completion: .contentProcessed { _ in })
    }
}
