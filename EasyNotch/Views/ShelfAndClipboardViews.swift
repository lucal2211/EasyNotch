import SwiftUI
import UniformTypeIdentifiers

// MARK: - Shelf

struct ShelfView: View {
    @EnvironmentObject var shelf: ShelfStore
    @EnvironmentObject var viewModel: NotchViewModel
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L("Shelf")).font(.system(size: 13, weight: .semibold))
                Text("\(shelf.items.count)").font(.system(size: 12)).foregroundStyle(Color.notchTertiary)
                if shelf.isConverting {
                    ProgressView().controlSize(.mini).padding(.leading, 4)
                    Text(L("Converting…")).font(.system(size: 11))
                } else if let message = shelf.message {
                    Text(message).font(.system(size: 11)).foregroundStyle(.orange).lineLimit(1)
                }
                Spacer()
                if !shelf.items.isEmpty {
                    let targets = FileConverter.targets(for: shelf.items)
                    if !targets.isEmpty {
                        Menu {
                            ForEach(targets) { target in
                                Button(target.title) { shelf.convert(shelf.items, to: target) }
                            }
                        } label: {
                            Label(L("Convert all"), systemImage: "arrow.triangle.2.circlepath").labelStyle(.iconOnly)
                        }
                        .menuStyle(.button).menuIndicator(.hidden).buttonStyle(.plain).fixedSize()
                        .help(L("Convert all"))
                        .disabled(shelf.isConverting)
                    }
                    Button { shelf.compress(shelf.items) } label: {
                        Label(L("Compress"), systemImage: "doc.zipper").labelStyle(.iconOnly)
                    }
                    .buttonStyle(.plain).help(L("Zip all"))
                    Button { shelf.airDrop(shelf.items) } label: {
                        Label(L("AirDrop"), systemImage: "dot.radiowaves.up.forward").labelStyle(.iconOnly)
                    }
                    .buttonStyle(.plain).help(L("Send all via AirDrop"))
                    Button { withAnimation { shelf.clear() } } label: {
                        Label(L("Clear"), systemImage: "trash").labelStyle(.iconOnly)
                    }
                    .buttonStyle(.plain).help(L("Clear shelf"))
                }
            }
            .foregroundStyle(Color.notchSecondary)

            if shelf.items.isEmpty {
                dropZone
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(shelf.items, id: \.self) { url in
                            FileTile(url: url)
                        }
                    }
                    .padding(4)
                }
                .frame(maxHeight: .infinity)
                .notchCard(settings.panelStyle)
                .overlay {
                    if viewModel.isDropTargeted {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Color.accentColor, lineWidth: 2)
                    }
                }
            }
        }
    }

    private var dropZone: some View {
        VStack(spacing: 8) {
            Image(systemName: "tray.and.arrow.down.fill").font(.system(size: 26))
            Text(L("Drop files here")).font(.system(size: 13, weight: .medium))
            Text(L("They stay where they are – the shelf only keeps a reference."))
                .font(.system(size: 11)).foregroundStyle(Color.notchTertiary)
        }
        .foregroundStyle(viewModel.isDropTargeted ? Color.accentColor : Color.notchSecondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                .foregroundStyle(viewModel.isDropTargeted ? Color.accentColor : Color.white.opacity(0.25))
        }
        .animation(.easeOut(duration: 0.15), value: viewModel.isDropTargeted)
    }
}

struct FileTile: View {
    let url: URL
    @EnvironmentObject var shelf: ShelfStore
    @State private var isHovering = false

    var body: some View {
        VStack(spacing: 5) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable()
                .frame(width: 52, height: 52)
            Text(url.lastPathComponent)
                .font(.system(size: 10))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(width: 78)
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(isHovering ? 0.12 : 0)))
        .overlay(alignment: .topTrailing) {
            if isHovering {
                Button { withAnimation { shelf.remove(url) } } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 14))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Color.black.opacity(0.6))
                }
                .buttonStyle(.plain)
                .offset(x: 4, y: -4)
            }
        }
        .onHover { isHovering = $0 }
        .onTapGesture(count: 2) { shelf.open(url) }
        .onTapGesture { shelf.quickLook(url) }
        .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
        .contextMenu {
            Button(L("Open")) { shelf.open(url) }
            Button(L("Quick Look")) { shelf.quickLook(url) }
            Button(L("Show in Finder")) { shelf.revealInFinder(url) }
            Divider()
            let targets = FileConverter.targets(for: [url])
            if !targets.isEmpty {
                Menu(L("Convert to")) {
                    ForEach(targets) { target in
                        Button(target.title) { shelf.convert([url], to: target) }
                    }
                }
                .disabled(shelf.isConverting)
            }
            Button(L("Compress")) { shelf.compress([url]) }
            Button(L("Move to…")) { shelf.transfer([url], move: true) }
            Button(L("Copy to…")) { shelf.transfer([url], move: false) }
            Button(L("AirDrop")) { shelf.airDrop([url]) }
            Divider()
            Button(L("Remove from Shelf")) { shelf.remove(url) }
        }
        .help(url.path)
    }
}

// MARK: - Clipboard

struct ClipboardView: View {
    @EnvironmentObject var clipboard: ClipboardStore
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var viewModel: NotchViewModel
    @EnvironmentObject var actions: NotchActions
    @State private var copiedID: UUID?
    @State private var query = ""
    @FocusState private var searching: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L("Clipboard")).font(.system(size: 13, weight: .semibold))
                Text("\(clipboard.items.count)").font(.system(size: 12)).foregroundStyle(Color.notchTertiary)
                Spacer()
                if !clipboard.items.isEmpty {
                    HStack(spacing: 4) {
                        Image(systemName: "magnifyingglass").font(.system(size: 10))
                        TextField(L("Search"), text: $query)
                            .textFieldStyle(.plain).font(.system(size: 11))
                            .focused($searching)
                            .frame(width: 120)
                        if !query.isEmpty {
                            Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                                .buttonStyle(.plain).font(.system(size: 10))
                        }
                    }
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Capsule().fill(Color.white.opacity(0.08)))
                    .contentShape(Capsule())
                    .simultaneousGesture(TapGesture().onEnded {
                        viewModel.isPinned = true
                        actions.makeKey()
                        searching = true
                    })
                }
                if !clipboard.items.isEmpty {
                    Button { withAnimation { clipboard.clear() } } label: {
                        Label(L("Clear"), systemImage: "trash").labelStyle(.iconOnly)
                    }
                    .buttonStyle(.plain).help(L("Clear history"))
                }
            }
            .foregroundStyle(Color.notchSecondary)

            if clipboard.items.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "doc.on.clipboard").font(.system(size: 24))
                    Text(L("Copied items appear here")).font(.system(size: 12))
                }
                .foregroundStyle(Color.notchSecondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 4) {
                        ForEach(clipboard.visibleItems(matching: query)) { item in
                            row(item)
                        }
                    }
                    .padding(6)
                }
                .notchCard(settings.panelStyle)
            }
        }
        .onDisappear { if searching { viewModel.isPinned = false } }
    }

    private func row(_ item: ClipboardItem) -> some View {
        HStack(spacing: 10) {
            thumbnail(item)
                .frame(width: 26, height: 26)
                .clipped()
            VStack(alignment: .leading, spacing: 1) {
                Text(item.preview).font(.system(size: 12)).lineLimit(1).truncationMode(.tail)
                Text([item.sourceApp, item.date.formatted(date: .omitted, time: .shortened)]
                        .compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 10)).foregroundStyle(Color.notchTertiary)
            }
            Spacer()
            if copiedID == item.id {
                Text(L("Copied")).font(.system(size: 10, weight: .semibold)).foregroundStyle(.green)
            } else if item.isPinned {
                Image(systemName: "pin.fill").font(.system(size: 9)).foregroundStyle(.orange)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(copiedID == item.id ? 0.1 : 0.0001)))
        .contentShape(Rectangle())
        .onTapGesture {
            clipboard.copy(item)
            withAnimation { copiedID = item.id }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                withAnimation { if copiedID == item.id { copiedID = nil } }
            }
        }
        .contextMenu {
            Button(L("Copy")) { clipboard.copy(item) }
            if case .text = item.content {
                Button(L("Copy as Plain Text")) { clipboard.copyPlain(item) }
            }
            Button(item.isPinned ? L("Unpin") : L("Pin")) { withAnimation { clipboard.togglePin(item) } }
            Divider()
            Button(L("Delete")) { clipboard.remove(item) }
        }
    }

    @ViewBuilder
    private func thumbnail(_ item: ClipboardItem) -> some View {
        switch item.content {
        case .text:
            Image(systemName: "text.alignleft").foregroundStyle(Color.notchSecondary)
        case .image(let image):
            // Size before clipping: an aspect-filled image otherwise spills over the row text
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                .frame(width: 26, height: 26)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        case .files(let urls):
            Image(nsImage: NSWorkspace.shared.icon(forFile: urls.first?.path ?? "")).resizable()
                .aspectRatio(contentMode: .fit)
        }
    }
}
