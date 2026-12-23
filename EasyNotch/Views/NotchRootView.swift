import SwiftUI
import UniformTypeIdentifiers

struct NotchRootView: View {
    @EnvironmentObject var viewModel: NotchViewModel
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var nowPlaying: NowPlayingService
    @EnvironmentObject var shelf: ShelfStore
    @EnvironmentObject var actions: NotchActions
    @State private var dropZone: DropZone = .shelf

    var body: some View {
        let size = viewModel.currentSize()
        let topRadius: CGFloat = viewModel.isExpanded ? 14 : 6
        let isCard = viewModel.activity?.isCard == true || (viewModel.activity == nil && viewModel.persistent?.isCard == true)
        let bottomRadius: CGFloat = viewModel.isExpanded ? 30 : (isCard ? 24 : 12)

        ZStack(alignment: .top) {
            background(topRadius: topRadius, bottomRadius: bottomRadius)
                .frame(width: size.width, height: size.height)
                .shadow(color: .black.opacity(viewModel.isExpanded ? 0.45 : 0), radius: 14, y: 6)

            content
                .frame(width: size.width, height: size.height, alignment: .top)
                .clipShape(NotchShape(topRadius: topRadius, bottomRadius: bottomRadius))

            if viewModel.isExpanded && settings.showResizeGrip {
                ResizeGrip(sideInset: topRadius, cornerRadius: bottomRadius)
                    .frame(width: size.width, height: size.height)
            }

            if viewModel.isExpanded && viewModel.isDropTargeted && settings.shelfEnabled {
                DropZonesView(zone: dropZone, notchHeight: viewModel.notchSize.height)
                    .frame(width: size.width, height: size.height)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .frame(width: size.width, height: size.height)
        .contentShape(NotchShape(topRadius: topRadius, bottomRadius: bottomRadius))
        .onDrop(of: [UTType.fileURL], delegate: NotchDropDelegate(
            width: size.width, isTargeted: $viewModel.isDropTargeted, zone: $dropZone, perform: handleDrop))
        .animation(.easeOut(duration: 0.15), value: viewModel.isDropTargeted)
        .contextMenu {
            Button(L("Settings…")) { actions.openSettings() }
            Divider()
            Button(L("Quit EasyNotch")) { NSApp.terminate(nil) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(viewModel.isResizing ? nil : .spring(response: 0.42, dampingFraction: 0.8), value: size)
        .environment(\.colorScheme, .dark)
        // The panel never becomes the active window when it opens on hover (that would steal
        // the keyboard). Liquid Glass and controls would then draw flat, so always draw them active.
        .environment(\.controlActiveState, .key)
        .environment(\.appearsActive, true)
        .foregroundStyle(.white)
    }

    @ViewBuilder
    private func background(topRadius: CGFloat, bottomRadius: CGFloat) -> some View {
        let shape = NotchShape(topRadius: topRadius, bottomRadius: bottomRadius)
        // Liquid Glass covers the whole open panel, top bar included, and the card-sized live
        // activities (notifications, approvals). The small wings next to the closed notch stay
        // black so they blend into the hardware.
        let isCard = viewModel.activity?.isCard == true || (viewModel.activity == nil && viewModel.persistent?.isCard == true)
        if settings.panelStyle == .glass && (viewModel.isExpanded || isCard) {
            ZStack(alignment: .top) {
                Color.clear
                    .glassEffect(.regular.tint(.black.opacity(settings.glassTint)), in: shape)
                // While music plays, the panel picks up a glow from the album cover
                if viewModel.isExpanded, let accent = nowPlaying.track?.accent, nowPlaying.track?.isPlaying == true {
                    RadialGradient(colors: [Color(nsColor: accent).opacity(0.35), .clear],
                                   center: .bottomLeading, startRadius: 10, endRadius: 420)
                        .clipShape(shape)
                        .allowsHitTesting(false)
                        .animation(.easeInOut(duration: 0.8), value: accent)
                }
            }
        } else {
            shape.fill(Color.black)
        }
    }

    @ViewBuilder
    private var content: some View {
        if viewModel.isExpanded {
            ExpandedNotchView()
                .transition(.identity)
        } else if let activity = viewModel.activity {
            ActivityView(activity: activity)
                .transition(.opacity)
        } else if let persistent = viewModel.persistent {
            PersistentView(persistent: persistent)
                .transition(.opacity)
        }
    }

    private func handleDrop(_ providers: [NSItemProvider], zone: DropZone) -> Bool {
        guard settings.shelfEnabled else { return false }
        let group = DispatchGroup()
        var urls: [URL] = []
        let lock = NSLock()
        for provider in providers {
            group.enter()
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                if let url { lock.lock(); urls.append(url); lock.unlock() }
                group.leave()
            }
        }
        group.notify(queue: .main) {
            switch zone {
            case .shelf:
                shelf.add(urls)
            case .airDrop:
                NSSharingService(named: .sendViaAirDrop)?.perform(withItems: urls)
            }
        }
        if zone == .shelf {
            viewModel.tab = .shelf
            viewModel.setExpanded(true)
        }
        return true
    }
}

// MARK: - Drop zones

enum DropZone { case shelf, airDrop }

/// Files dragged onto the open notch: the right third sends them with AirDrop,
/// the rest puts them on the shelf.
struct NotchDropDelegate: DropDelegate {
    let width: CGFloat
    @Binding var isTargeted: Bool
    @Binding var zone: DropZone
    let perform: ([NSItemProvider], DropZone) -> Bool

    private func zone(at location: CGPoint) -> DropZone {
        location.x > width * 0.66 ? .airDrop : .shelf
    }

    func validateDrop(info: DropInfo) -> Bool { info.hasItemsConforming(to: [.fileURL]) }
    func dropEntered(info: DropInfo) { isTargeted = true; zone = zone(at: info.location) }
    func dropUpdated(info: DropInfo) -> DropProposal? {
        let current = zone(at: info.location)
        if current != zone { zone = current }
        return DropProposal(operation: .copy)
    }
    func dropExited(info: DropInfo) { isTargeted = false }
    func performDrop(info: DropInfo) -> Bool {
        isTargeted = false
        return perform(info.itemProviders(for: [.fileURL]), zone(at: info.location))
    }
}

struct DropZonesView: View {
    let zone: DropZone
    let notchHeight: CGFloat

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 10) {
                tile(.shelf, symbol: "tray.and.arrow.down.fill", title: L("Shelf"))
                    .frame(width: (geometry.size.width - 44 - 10) * 0.66 - 10)
                tile(.airDrop, symbol: "dot.radiowaves.left.and.right", title: L("AirDrop"))
            }
            .padding(.horizontal, 22)
            .padding(.top, notchHeight + 14)
            .padding(.bottom, 16)
        }
        .background(Color.black.opacity(0.35))
    }

    private func tile(_ kind: DropZone, symbol: String, title: String) -> some View {
        let active = zone == kind
        return VStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 26, weight: .semibold))
            Text(title).font(.system(size: 13, weight: .semibold))
        }
        .foregroundStyle(active ? Color.white : Color.white.opacity(0.55))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .fill(active ? Color.accentColor.opacity(0.35) : Color.white.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [7, 5]))
            .foregroundStyle(active ? Color.accentColor : Color.white.opacity(0.25)))
        .scaleEffect(active ? 1.02 : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: active)
    }
}

// MARK: - Collapsed: persistent content

struct PersistentView: View {
    let persistent: PersistentActivity
    @EnvironmentObject var viewModel: NotchViewModel
    @EnvironmentObject var timer: TimerService
    @EnvironmentObject var focus: FocusService
    @EnvironmentObject var recorder: ScreenRecorder
    @EnvironmentObject var show: ShowTimerService

    var body: some View {
        switch persistent {
        case .showTimer:
            TimelineView(.periodic(from: .now, by: 0.5)) { context in
                let level = show.level(at: context.date)
                wings {
                    Text(show.label.isEmpty ? L("Show") : show.label)
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1).frame(maxWidth: 74, alignment: .leading)
                        .foregroundStyle(Color.notchSecondary)
                } right: {
                    Text(show.display(at: context.date))
                        .font(.system(size: 13, weight: .bold).monospacedDigit())
                        .foregroundStyle(show.isPaused ? Color.notchSecondary : level.color)
                }
            }
        case .focus:
            let tint: Color = focus.phase?.isBreak == true ? .green : .red
            wings {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    ZStack {
                        Circle().stroke(tint.opacity(0.25), lineWidth: 2.5)
                        Circle().trim(from: 0, to: focus.progress(at: context.date))
                            .stroke(tint, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Image(systemName: focus.phase?.symbol ?? "brain.head.profile")
                            .font(.system(size: 8, weight: .bold)).foregroundStyle(tint)
                    }
                    .frame(width: 18, height: 18)
                }
            } right: {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(focus.display(at: context.date))
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .foregroundStyle(focus.isPaused ? Color.notchSecondary : tint)
                }
            }
        case .nextEvent(let event):
            NextEventWings(event: event)
        case .screenRecording:
            wings {
                Circle().fill(.red).frame(width: 9, height: 9)
                    .shadow(color: .red, radius: 3)
            } right: {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(recorder.elapsed(at: context.date))
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.red)
                }
            }
        case .captions:
            CaptionsCard()
        case .download(let download):
            wings {
                Image(systemName: "arrow.down.circle.fill").foregroundStyle(.blue)
            } right: {
                if let fraction = download.fraction {
                    ZStack {
                        Circle().stroke(Color.blue.opacity(0.25), lineWidth: 2.5)
                        Circle().trim(from: 0, to: fraction)
                            .stroke(Color.blue, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    .frame(width: 16, height: 16)
                    .animation(.easeOut(duration: 0.3), value: fraction)
                } else {
                    ProgressView().controlSize(.mini)
                }
            }
        case .nowPlaying(let lyric):
            NowPlayingWings(lyric: lyric)
        case .timer:
            wings {
                Image(systemName: timer.mode == .stopwatch ? "stopwatch.fill" : "timer")
                    .foregroundStyle(.orange)
            } right: {
                TimelineView(.periodic(from: .now, by: 0.5)) { context in
                    Text(timer.display(at: context.date))
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .foregroundStyle(timer.isPaused ? Color.notchSecondary : .orange)
                }
            }
        case .recording:
            wings {
                Circle().fill(.red).frame(width: 8, height: 8)
            } right: {
                Image(systemName: "waveform").foregroundStyle(.red)
                    .symbolEffect(.variableColor.iterative)
            }
        case .keepAwake:
            wings {
                Image(systemName: "cup.and.saucer.fill").foregroundStyle(.yellow)
            } right: {
                EmptyView()
            }
        }
    }

    private func wings<Left: View, Right: View>(@ViewBuilder left: () -> Left, @ViewBuilder right: () -> Right) -> some View {
        HStack(spacing: 0) {
            left().padding(.leading, 14)
            Spacer(minLength: viewModel.notchSize.width)
            right().padding(.trailing, 14)
        }
        .font(.system(size: 13, weight: .semibold))
        .frame(height: viewModel.notchSize.height)
    }
}

/// "Mathe 3 · in 8 min" next to the closed notch shortly before an event.
struct NextEventWings: View {
    let event: CalendarService.Event
    @EnvironmentObject var viewModel: NotchViewModel

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 7) {
                RoundedRectangle(cornerRadius: 1.5).fill(Color(nsColor: event.color)).frame(width: 3, height: 16)
                Text(event.title).lineLimit(1).truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 14)
            Spacer(minLength: viewModel.notchSize.width)
            TimelineView(.periodic(from: .now, by: 15)) { context in
                let minutes = Int(ceil(event.start.timeIntervalSince(context.date) / 60))
                VStack(alignment: .trailing, spacing: 0) {
                    Text(minutes <= 0 ? L("Now") : LF("in %d min", minutes))
                        .foregroundStyle(minutes <= 2 ? .orange : .white)
                    if let location = event.location, !location.isEmpty {
                        Text(location).font(.system(size: 9)).foregroundStyle(Color.notchSecondary).lineLimit(1)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.trailing, 14)
        }
        .font(.system(size: 12, weight: .semibold))
        .frame(height: viewModel.notchSize.height)
    }
}

/// Live captions below the closed notch.
struct CaptionsCard: View {
    @EnvironmentObject var viewModel: NotchViewModel
    @EnvironmentObject var transcription: TranscriptionService

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            if transcription.mode == .lecture {
                VStack(spacing: 3) {
                    Circle().fill(.red).frame(width: 8, height: 8)
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text(transcription.elapsed(at: context.date))
                            .font(.system(size: 9, weight: .semibold).monospacedDigit()).foregroundStyle(.red)
                    }
                }
                .frame(width: 34)
            } else {
                Image(systemName: "captions.bubble.fill").foregroundStyle(Color.notchSecondary).frame(width: 34)
            }
            Text(transcription.caption.isEmpty ? L("Listening…") : transcription.caption)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(transcription.caption.isEmpty ? Color.notchSecondary : .white)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .bottomLeading)
                .animation(.easeOut(duration: 0.15), value: transcription.caption)
        }
        .padding(.horizontal, 16)
        .padding(.top, viewModel.notchSize.height + 4)
        .padding(.bottom, 8)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

struct NowPlayingWings: View {
    var lyric: String?
    @EnvironmentObject var viewModel: NotchViewModel
    @EnvironmentObject var nowPlaying: NowPlayingService

    var body: some View {
        let height = viewModel.notchSize.height
        HStack(spacing: 0) {
            HStack(spacing: 8) {
                artwork
                    .frame(width: height - 10, height: height - 10)
                if let lyric, !lyric.isEmpty {
                    Text(lyric)
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .foregroundStyle(.white.opacity(0.85))
                        .id(lyric)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.leading, 12)
            .animation(.easeOut(duration: 0.25), value: lyric)
            Spacer(minLength: viewModel.notchSize.width)
            EqualizerView(isPlaying: nowPlaying.track?.isPlaying ?? false,
                          color: nowPlaying.track?.accent.map { Color(nsColor: $0) } ?? .white)
                .frame(width: height - 10)
                .padding(.trailing, 12)
        }
        .frame(height: height)
    }

    @ViewBuilder
    private var artwork: some View {
        if let image = nowPlaying.track?.artwork {
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .shadow(color: (nowPlaying.track?.accent.map { Color(nsColor: $0) } ?? .clear).opacity(0.8), radius: 5)
        } else {
            Image(systemName: "music.note").font(.system(size: 12, weight: .semibold))
        }
    }
}

// MARK: - Collapsed: live activities

struct ActivityView: View {
    let activity: LiveActivity
    @EnvironmentObject var viewModel: NotchViewModel

    var body: some View {
        switch activity {
        case .notification(let notification):
            NotificationCardView(notification: notification)
                .padding(.top, viewModel.notchSize.height)
        case .approval(let session):
            ApprovalCardView(session: session)
                .padding(.top, viewModel.notchSize.height)
        case .camera(let alert):
            CameraAlertCard(alert: alert)
                .padding(.top, viewModel.notchSize.height)
        case .hint(let symbol, let text, let tint):
            HStack(spacing: 0) {
                Image(systemName: symbol)
                    .foregroundStyle(tint.color)
                    .frame(width: 96, alignment: .leading)
                    .padding(.leading, 14)
                Spacer(minLength: viewModel.notchSize.width)
                Text(text)
                    .foregroundStyle(tint.color)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: 96, alignment: .trailing)
                    .padding(.trailing, 14)
            }
            .font(.system(size: 12, weight: .semibold))
            .frame(height: viewModel.notchSize.height)
        default:
            wings
        }
    }

    private var wings: some View {
        HStack(spacing: 0) {
            left
                .frame(width: NotchViewModel.wingWidth - 14, alignment: .leading)
                .padding(.leading, 14)
            Spacer(minLength: viewModel.notchSize.width)
            right
                .frame(width: NotchViewModel.wingWidth - 14, alignment: .trailing)
                .padding(.trailing, 14)
        }
        .frame(height: viewModel.notchSize.height)
        .font(.system(size: 13, weight: .semibold))
    }

    @ViewBuilder
    private var left: some View {
        switch activity {
        case .volume(let level, let muted):
            Image(systemName: muted || level < 0.01 ? "speaker.slash.fill"
                  : level < 0.34 ? "speaker.wave.1.fill" : level < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill")
                .contentTransition(.symbolEffect(.replace))
        case .brightness(let level):
            Image(systemName: level < 0.5 ? "sun.min.fill" : "sun.max.fill")
        case .power(_, let charging):
            Image(systemName: charging ? "bolt.fill" : "powerplug.portrait.fill")
                .foregroundStyle(charging ? .green : .white)
        case .audioOutput(_, let symbol):
            Image(systemName: symbol)
        case .agent(let session):
            HStack(spacing: 5) {
                Circle().fill(Color(nsColor: session.kind.color)).frame(width: 8, height: 8)
                Image(systemName: "sparkles")
            }
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private var right: some View {
        switch activity {
        case .volume(let level, let muted):
            LevelBar(value: muted ? 0 : Double(level)).frame(width: 44)
        case .brightness(let level):
            LevelBar(value: Double(level), tint: .yellow).frame(width: 44)
        case .power(let level, let charging):
            Text("\(level)%").foregroundStyle(charging ? .green : .white).monospacedDigit()
        case .audioOutput(let name, _):
            Text(name).font(.system(size: 10, weight: .medium)).lineLimit(1).minimumScaleFactor(0.7)
        case .agent(let session):
            Text(session.status.shortTitle)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(session.status.color)
                .lineLimit(1)
        default:
            EmptyView()
        }
    }
}

extension HintTint {
    var color: Color {
        switch self {
        case .white: return .white
        case .green: return .green
        case .orange: return .orange
        case .red: return .red
        case .blue: return .blue
        case .yellow: return .yellow
        }
    }
}

extension AgentSession.Status {
    var shortTitle: String {
        switch self {
        case .idle: return L("Ready")
        case .working: return L("Working")
        case .waiting: return L("Waiting")
        case .done: return L("Done")
        case .failed: return L("Failed")
        }
    }

    var color: Color {
        switch self {
        case .idle: return .notchSecondary
        case .working: return .blue
        case .waiting: return .orange
        case .done: return .green
        case .failed: return .red
        }
    }
}

extension NSImage {
    /// Average color of the image, used to tint the equalizer.
    var averageColor: NSColor? {
        guard let tiff = tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
              let small = bitmap.cgImage.flatMap({ image -> NSBitmapImageRep? in
                  let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1, pixelsHigh: 1, bitsPerSample: 8,
                                             samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                             colorSpaceName: .deviceRGB, bytesPerRow: 4, bitsPerPixel: 32)
                  guard let rep, let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
                  context.cgContext.interpolationQuality = .medium
                  context.cgContext.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
                  return rep
              }),
              let color = small.colorAt(x: 0, y: 0) else { return nil }
        // Lighten dark covers so the bars stay visible
        let brightness = max(color.brightnessComponent, 0.55)
        return NSColor(hue: color.hueComponent, saturation: min(color.saturationComponent, 0.8),
                       brightness: brightness, alpha: 1)
    }
}

/// A Home Assistant camera picture that pops out of the notch when a sensor triggers.
struct CameraAlertCard: View {
    let alert: CameraAlert
    @EnvironmentObject var viewModel: NotchViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "video.fill").foregroundStyle(.red)
                Text(alert.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Spacer()
                Text(alert.subtitle).font(.system(size: 10)).foregroundStyle(Color.notchSecondary).lineLimit(1)
            }
            ZStack {
                Color.white.opacity(0.06)
                if let image = alert.image {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Image(systemName: "video.slash").foregroundStyle(Color.notchTertiary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 12)
        .padding(.top, 6)
        .onHover { viewModel.holdActivity($0) }
        .onTapGesture { viewModel.clearActivity() }
    }
}

/// Corner handle of the open notch, drawn like the one in Stage Manager on the iPad: a short arc
/// that follows the rounded corner just inside the edge. Drag it to change the panel's size
/// (switches to Custom). The panel stays centred under the notch, so the width grows on both sides.
struct ResizeGrip: View {
    /// The notch shape's flared top pushes its sides in by this much.
    let sideInset: CGFloat
    let cornerRadius: CGFloat
    @EnvironmentObject var viewModel: NotchViewModel
    @EnvironmentObject var settings: AppSettings
    @State private var startSize: CGSize?
    @State private var startMouse: NSPoint?
    @State private var isHovering = false

    /// Distance of the arc from the panel's edge.
    private let inset: CGFloat = 7

    var body: some View {
        let active = isHovering || viewModel.isResizing
        CornerArc(sideInset: sideInset, cornerRadius: cornerRadius, inset: inset)
            .trim(from: 0.18, to: 0.82)
            .stroke(Color.white.opacity(active ? 0.85 : 0.4),
                    style: StrokeStyle(lineWidth: active ? 5 : 4, lineCap: .round))
            .contentShape(CornerHitArea(sideInset: sideInset, size: 46))
            .animation(.easeOut(duration: 0.12), value: active)
            .onHover { hovering in
                guard hovering != isHovering else { return }
                isHovering = hovering
                if hovering { NSCursor.frameResize(position: .bottomRight, directions: .all).push() } else { NSCursor.pop() }
            }
            .gesture(
                // The gesture's own coordinates belong to the window, which is re-centred while the
                // panel grows; the pointer's position on screen is the only stable reference.
                DragGesture(minimumDistance: 1)
                    .onChanged { _ in
                        let mouse = NSEvent.mouseLocation
                        if startSize == nil {
                            startSize = NotchViewModel.expandedSize
                            startMouse = mouse
                            viewModel.isResizing = true
                        }
                        guard let start = startSize, let origin = startMouse else { return }
                        let size = PanelSize.clamp(CGSize(width: start.width + 2 * (mouse.x - origin.x),
                                                          height: start.height + (origin.y - mouse.y)))
                        if settings.panelSize != .custom { settings.panelSize = .custom }
                        if settings.customPanelWidth != size.width { settings.customPanelWidth = size.width }
                        if settings.customPanelHeight != size.height { settings.customPanelHeight = size.height }
                    }
                    .onEnded { _ in
                        startSize = nil
                        startMouse = nil
                        viewModel.isResizing = false
                    }
            )
            .help(L("Drag to resize the notch. Double-click to reset."))
            .onTapGesture(count: 2) {
                settings.panelSize = .standard
            }
    }
}

/// The bottom-right corner of the notch shape, moved inwards by `inset` (same curve as NotchShape).
private struct CornerArc: Shape {
    let sideInset: CGFloat
    let cornerRadius: CGFloat
    let inset: CGFloat

    func path(in rect: CGRect) -> Path {
        let corner = CGPoint(x: rect.maxX - sideInset - inset, y: rect.maxY - inset)
        let radius = max(6, cornerRadius - inset)
        var path = Path()
        path.move(to: CGPoint(x: corner.x, y: corner.y - radius))
        path.addQuadCurve(to: CGPoint(x: corner.x - radius, y: corner.y), control: corner)
        return path
    }
}

/// Clickable square in the bottom-right corner of the panel's body.
private struct CornerHitArea: Shape {
    let sideInset: CGFloat
    let size: CGFloat

    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.maxX - sideInset - size, y: rect.maxY - size, width: size, height: size))
    }
}
