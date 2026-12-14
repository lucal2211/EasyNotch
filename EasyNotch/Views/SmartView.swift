import SwiftUI

/// Home Assistant tiles and custom widgets.
struct SmartView: View {
    @EnvironmentObject var homeAssistant: HomeAssistantService
    @EnvironmentObject var widgets: CustomWidgetService
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var actions: NotchActions
    @EnvironmentObject var homeShortcuts: HomeShortcutsService
    #if PERSONAL
    @EnvironmentObject var gameServers: GameServerService
    private var hasServers: Bool { !gameServers.servers.isEmpty }
    #else
    private var hasServers: Bool { false }
    #endif

    private let columns = [GridItem(.adaptive(minimum: 120, maximum: 200), spacing: 8)]

    var body: some View {
        Group {
            if !homeAssistant.isConfigured && widgets.widgets.isEmpty && homeShortcuts.tiles.isEmpty && !hasServers {
                VStack(spacing: 8) {
                    Image(systemName: "house.fill").font(.system(size: 24))
                    Text(L("Connect Home Assistant, add HomeKit devices through Shortcuts or add your own widgets in Settings → Smart Home."))
                        .font(.system(size: 12)).multilineTextAlignment(.center)
                    Button(L("Open Settings")) { actions.openSettings() }.controlSize(.small)
                }
                .foregroundStyle(Color.notchSecondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .notchCard(settings.panelStyle)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(homeShortcuts.tiles) { tile in
                            HomeShortcutTileView(tile: tile)
                        }
                        ForEach(homeAssistant.entities) { entity in
                            if entity.domain == "camera" {
                                CameraTile(entity: entity)
                            } else {
                                EntityTile(entity: entity)
                            }
                        }
                        ForEach(widgets.widgets) { widget in
                            WidgetTile(widget: widget)
                        }
                        #if PERSONAL
                        ForEach(gameServers.servers) { server in
                            ServerTile(server: server)
                        }
                        #endif
                    }
                    #if PERSONAL
                    if let message = gameServers.message {
                        Text(message).font(.system(size: 10)).foregroundStyle(Color.notchSecondary)
                    }
                    #endif
                    if let error = homeAssistant.error {
                        Text(error).font(.system(size: 10)).foregroundStyle(.orange)
                    }
                    if let error = homeShortcuts.error {
                        Text(error).font(.system(size: 10)).foregroundStyle(.orange)
                    }
                }
            }
        }
        .onAppear {
            homeAssistant.start()
            widgets.start()
            homeShortcuts.start()
            #if PERSONAL
            gameServers.refreshAll()
            #endif
        }
        .onDisappear {
            homeAssistant.stop()
            homeShortcuts.stop()
        }
    }
}

private struct EntityTile: View {
    let entity: HomeAssistantService.Entity
    @EnvironmentObject var homeAssistant: HomeAssistantService
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: entity.symbol)
                    .font(.system(size: 16))
                    .foregroundStyle(entity.isOn ? .yellow : Color.notchSecondary)
                Spacer()
                if entity.domain == "cover" {
                    HStack(spacing: 2) {
                        coverButton("chevron.up", "open_cover")
                        coverButton("stop.fill", "stop_cover")
                        coverButton("chevron.down", "close_cover")
                    }
                }
            }
            Text(entity.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
            Text(stateText).font(.system(size: 10)).foregroundStyle(Color.notchSecondary).lineLimit(1)
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 74, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(entity.isOn ? Color.yellow.opacity(0.14) : Color.white.opacity(0.06)))
        .notchCard(settings.panelStyle, radius: 14)
        .contentShape(Rectangle())
        .onTapGesture { homeAssistant.activate(entity) }
    }

    private var stateText: String {
        switch entity.state {
        case "on": return L("On")
        case "off": return L("Off")
        case "open": return L("Open")
        case "closed": return L("Closed")
        case "unavailable": return L("Unavailable")
        default: return entity.unit.map { "\(entity.state) \($0)" } ?? entity.state
        }
    }

    private func coverButton(_ symbol: String, _ service: String) -> some View {
        Button { homeAssistant.cover(entity, service) } label: {
            Image(systemName: symbol).font(.system(size: 9, weight: .bold)).frame(width: 18, height: 18)
        }
        .buttonStyle(.plain)
        .background(Circle().fill(Color.white.opacity(0.12)))
    }
}

private struct CameraTile: View {
    let entity: HomeAssistantService.Entity
    @EnvironmentObject var homeAssistant: HomeAssistantService

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            if let image = homeAssistant.snapshots[entity.id] {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                Color.white.opacity(0.06)
                Image(systemName: "video.fill").foregroundStyle(Color.notchTertiary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Text(entity.name)
                .font(.system(size: 10, weight: .semibold))
                .padding(.horizontal, 6).padding(.vertical, 3)
                .background(Capsule().fill(.black.opacity(0.5)))
                .padding(6)
        }
        .frame(maxWidth: .infinity, minHeight: 74, maxHeight: 74)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// A HomeKit device or scene, controlled through a shortcut.
private struct HomeShortcutTileView: View {
    let tile: HomeShortcutTile
    @EnvironmentObject var homeShortcuts: HomeShortcutsService
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        let status = homeShortcuts.statuses[tile.id]
        let isOn = status.map(Self.looksOn) ?? false
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: tile.symbol)
                    .font(.system(size: 16))
                    .foregroundStyle(isOn ? .yellow : Color.notchSecondary)
                Spacer()
                if homeShortcuts.running.contains(tile.id) {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: "house.fill").font(.system(size: 9)).foregroundStyle(Color.notchTertiary)
                }
            }
            Text(tile.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
            Text(status ?? L("HomeKit")).font(.system(size: 10)).foregroundStyle(Color.notchSecondary).lineLimit(1)
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 74, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(isOn ? Color.yellow.opacity(0.14) : Color.white.opacity(0.06)))
        .notchCard(settings.panelStyle, radius: 14)
        .contentShape(Rectangle())
        .onTapGesture { homeShortcuts.run(tile) }
        .help(tile.shortcut)
    }

    /// Status texts like "On", "Ein", "1", "true" or "open" color the tile.
    private static func looksOn(_ text: String) -> Bool {
        ["on", "ein", "an", "1", "true", "yes", "ja", "open", "offen", "geöffnet"].contains(text.lowercased())
    }
}

private struct WidgetTile: View {
    let widget: CustomWidget
    @EnvironmentObject var widgets: CustomWidgetService
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        let result = widgets.results[widget.id]
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: widget.symbol)
                    .font(.system(size: 16))
                    .foregroundStyle(result.map { $0.ok ? Color.green : Color.red } ?? Color.notchSecondary)
                Spacer()
                Circle().fill(result.map { $0.ok ? Color.green : Color.red } ?? Color.gray).frame(width: 7, height: 7)
            }
            Text(widget.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
            Text(result?.text ?? "…").font(.system(size: 10).monospacedDigit())
                .foregroundStyle(Color.notchSecondary).lineLimit(1)
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 74, alignment: .topLeading)
        .notchCard(settings.panelStyle, radius: 14)
        .contentShape(Rectangle())
        .onTapGesture { widgets.refreshAll() }
        .help(widget.value)
    }
}

// MARK: - Approval card (live activity)

struct ApprovalCardView: View {
    let session: AgentSession
    @EnvironmentObject var agents: AgentService
    @EnvironmentObject var viewModel: NotchViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Circle().fill(Color(nsColor: session.kind.color)).frame(width: 9, height: 9)
                Text(LF("%@ wants to use %@", session.kind.title, session.approval?.tool ?? ""))
                    .font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Spacer()
                Text(session.project).font(.system(size: 10)).foregroundStyle(Color.notchTertiary)
            }
            if let summary = session.approval?.summary, !summary.isEmpty {
                Text(summary)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Color.notchSecondary)
                    .lineLimit(2)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.08)))
            }
            HStack(spacing: 8) {
                Button { decide("allow") } label: { Label(L("Allow"), systemImage: "checkmark") }
                    .buttonStyle(.glassProminent).tint(.green)
                Button { decide("deny") } label: { Label(L("Deny"), systemImage: "xmark") }
                    .buttonStyle(.glass)
                Spacer()
                Button(L("Answer in terminal")) { decide("ask") }
                    .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(Color.notchSecondary)
            }
            .controlSize(.small)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .onHover { viewModel.holdActivity($0) }
    }

    private func decide(_ behavior: String) {
        agents.decide(session, behavior)
        viewModel.clearActivity()
    }
}
