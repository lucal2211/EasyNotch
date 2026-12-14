#if PERSONAL
import SwiftUI

/// Tile for one game server in the Smart Home tab (local builds only).
struct ServerTile: View {
    let server: GameServerService.Server
    @EnvironmentObject var servers: GameServerService
    @EnvironmentObject var settings: AppSettings
    @State private var confirmStop = false

    var body: some View {
        let status = servers.statuses[server.id]
        let color: Color = status == nil ? .gray : status!.online ? .green : .red
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: server.kind.symbol).font(.system(size: 15)).foregroundStyle(color)
                Spacer()
                if servers.busy.contains(server.id) {
                    ProgressView().controlSize(.mini)
                } else {
                    Circle().fill(color).frame(width: 7, height: 7)
                }
            }
            Text(server.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
            Text(subtitle(status)).font(.system(size: 10).monospacedDigit())
                .foregroundStyle(Color.notchSecondary).lineLimit(1)
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 74, alignment: .topLeading)
        .notchCard(settings.panelStyle, radius: 14)
        .contentShape(Rectangle())
        .onTapGesture { servers.refresh(server) }
        .help(status?.playerNames.isEmpty == false ? status!.playerNames.joined(separator: ", ") : "\(server.host):\(server.port)")
        .contextMenu {
            Button("Refresh") { servers.refresh(server) }
            Divider()
            switch server.kind {
            case .minecraft:
                Button("Start") { servers.perform(.start, on: server) }
                Button("Restart") { servers.perform(.restart, on: server) }
                Button("Backup") { servers.perform(.backup, on: server) }
                Button("Stop", role: .destructive) { servers.perform(.stop, on: server) }
            case .ark:
                Button("Save world") { servers.perform(.saveWorld, on: server) }
                Button("Save and stop…", role: .destructive) { confirmStop = true }
            }
        }
        .alert("Stop \(server.name)?", isPresented: $confirmStop) {
            Button("Stop", role: .destructive) { servers.perform(.arkStop, on: server) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The world is saved first. The server manager may restart it.")
        }
    }

    private func subtitle(_ status: GameServerService.Status?) -> String {
        guard let status else { return "…" }
        guard status.online else { return "Offline" }
        var parts: [String] = []
        if let players = status.players {
            parts.append(status.maxPlayers.map { "\(players)/\($0) players" } ?? "\(players) players")
        }
        if !status.detail.isEmpty { parts.append(status.detail) }
        return parts.isEmpty ? "Online" : parts.joined(separator: " · ")
    }
}

/// Settings section for the game servers.
struct GameServerSettings: View {
    @EnvironmentObject var servers: GameServerService
    @State private var craftyToken = Keychain.read(GameServerService.craftyTokenAccount) ?? ""
    @State private var rconPassword = Keychain.read(GameServerService.rconPasswordAccount) ?? ""

    var body: some View {
        Section("Game servers (local build only)") {
            ForEach($servers.servers) { $server in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Image(systemName: server.kind.symbol).foregroundStyle(.secondary)
                        TextField("Name", text: $server.name)
                        Button(role: .destructive) {
                            servers.servers.removeAll { $0.id == server.id }
                        } label: { Image(systemName: "trash") }
                        .buttonStyle(.borderless)
                    }
                    HStack {
                        TextField("Host", text: $server.host, prompt: Text("example.ddns.net"))
                        TextField(server.kind == .ark ? "RCON port" : "Port", value: $server.port, format: .number.grouping(.never))
                            .frame(width: 110)
                        if server.kind == .minecraft {
                            TextField("Crafty ID", text: $server.craftyID).frame(width: 90)
                        }
                    }
                    .font(.system(size: 12, design: .monospaced))
                }
                .padding(.vertical, 3)
            }
            HStack {
                Button { servers.add(.minecraft) } label: { Label("Add Minecraft", systemImage: "plus") }
                Button { servers.add(.ark) } label: { Label("Add ARK", systemImage: "plus") }
                Spacer()
                Button("Refresh all") { servers.refreshAll() }
            }
            TextField("Crafty Controller URL", text: $servers.craftyURL, prompt: Text("https://server:8443"))
            SecureField("Crafty API token", text: $craftyToken)
                .onChange(of: craftyToken) { Keychain.write(craftyToken, account: GameServerService.craftyTokenAccount) }
            SecureField("ARK admin password (RCON)", text: $rconPassword)
                .onChange(of: rconPassword) { Keychain.write(rconPassword, account: GameServerService.rconPasswordAccount) }
            Text("ARK needs RCONEnabled=True and an RCON port per server. A new ARK entry takes the last host and the next port.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
#endif
