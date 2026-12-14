import SwiftUI

/// One card per script plugin (see PluginService).
struct PluginsView: View {
    @EnvironmentObject var plugins: PluginService
    @EnvironmentObject var settings: AppSettings

    private let columns = [GridItem(.adaptive(minimum: 200, maximum: 330), spacing: 8, alignment: .top)]

    var body: some View {
        Group {
            if plugins.plugins.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "puzzlepiece.extension.fill").font(.system(size: 24))
                    Text(L("Put executable scripts in the Plugins folder. Each one becomes a card here."))
                        .font(.system(size: 12)).multilineTextAlignment(.center)
                    HStack {
                        Button(L("Open Plugins Folder")) { NSWorkspace.shared.open(PluginService.folder) }
                        Button(L("Add Example")) { plugins.createExample() }
                    }
                    .controlSize(.small)
                }
                .foregroundStyle(Color.notchSecondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .notchCard(settings.panelStyle)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(plugins.plugins) { plugin in
                            PluginCard(plugin: plugin)
                        }
                    }
                }
            }
        }
        .onAppear { plugins.start() }
    }
}

private struct PluginCard: View {
    let plugin: PluginService.Plugin
    @EnvironmentObject var plugins: PluginService
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: plugin.symbol).foregroundStyle(Color.notchSecondary)
                Text(plugin.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Spacer()
                Button { plugins.refresh(plugin) } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.plain).font(.system(size: 10)).foregroundStyle(Color.notchTertiary)
            }
            if let error = plugin.error {
                Text(error).font(.system(size: 10)).foregroundStyle(.orange).lineLimit(3)
            }
            ForEach(plugin.items) { item in
                row(item)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .notchCard(settings.panelStyle, radius: 14)
        .contextMenu {
            Button(L("Refresh")) { plugins.refresh(plugin) }
            Button(L("Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([plugin.url]) }
            Button(L("Edit Script")) { NSWorkspace.shared.open([plugin.url], withApplicationAt: URL(fileURLWithPath: "/System/Applications/TextEdit.app"), configuration: NSWorkspace.OpenConfiguration()) }
        }
    }

    @ViewBuilder
    private func row(_ item: PluginService.Item) -> some View {
        switch item.kind {
        case .text:
            HStack(spacing: 5) {
                if let symbol = item.symbol { Image(systemName: symbol) }
                Text(item.text).lineLimit(2)
            }
            .font(.system(size: 11))
            .foregroundStyle(color(item.color) ?? .white)
        case .value:
            HStack {
                Text(item.label).foregroundStyle(Color.notchSecondary)
                Spacer()
                Text(item.value).monospacedDigit().foregroundStyle(color(item.color) ?? .white)
            }
            .font(.system(size: 11)).lineLimit(1)
        case .progress:
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(item.label).foregroundStyle(Color.notchSecondary)
                    Spacer()
                    Text("\(Int((item.progress * 100).rounded())) %").monospacedDigit()
                }
                .font(.system(size: 11))
                LevelBar(value: item.progress, tint: color(item.color) ?? .blue)
            }
        case .button:
            Button { plugins.perform(item, in: plugin) } label: {
                Label(item.text, systemImage: item.symbol ?? "play.fill")
            }
            .buttonStyle(.glass).controlSize(.small)
        case .toggle:
            Toggle(item.text, isOn: Binding(get: { item.isOn }, set: { _ in plugins.perform(item, in: plugin) }))
                .toggleStyle(.switch).controlSize(.mini).font(.system(size: 11))
        }
    }

    private func color(_ name: String?) -> Color? {
        switch name?.lowercased() {
        case "red": return .red
        case "orange": return .orange
        case "yellow": return .yellow
        case "green": return .green
        case "blue": return .blue
        case "purple": return .purple
        case "gray", "grey", "secondary": return .notchSecondary
        case let hex? where hex.hasPrefix("#"): return NSColor(hex: hex).map { Color(nsColor: $0) }
        default: return nil
        }
    }
}
