import SwiftUI
import UniformTypeIdentifiers

struct NotchRootView: View {
    @EnvironmentObject var viewModel: NotchViewModel
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var nowPlaying: NowPlayingService
    @EnvironmentObject var shelf: ShelfStore
    @EnvironmentObject var actions: NotchActions

    var body: some View {
        let size = viewModel.currentSize()
        let topRadius: CGFloat = viewModel.isExpanded ? 14 : 6
        let bottomRadius: CGFloat = viewModel.isExpanded ? 30 : (viewModel.activity?.isCard == true ? 24 : 12)

        ZStack(alignment: .top) {
            background(topRadius: topRadius, bottomRadius: bottomRadius)
                .frame(width: size.width, height: size.height)
                .shadow(color: .black.opacity(viewModel.isExpanded ? 0.45 : 0), radius: 14, y: 6)

            content
                .frame(width: size.width, height: size.height, alignment: .top)
                .clipShape(NotchShape(topRadius: topRadius, bottomRadius: bottomRadius))
        }
        .frame(width: size.width, height: size.height)
        .contentShape(NotchShape(topRadius: topRadius, bottomRadius: bottomRadius))
        .onDrop(of: [UTType.fileURL], isTargeted: $viewModel.isDropTargeted, perform: handleDrop)
        .contextMenu {
            Button(L("Settings…")) { actions.openSettings() }
            Divider()
            Button(L("Quit EasyNotch")) { NSApp.terminate(nil) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.spring(response: 0.42, dampingFraction: 0.8), value: size)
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
        if viewModel.isExpanded && settings.panelStyle == .glass {
            ZStack(alignment: .top) {
                shape.fill(Color.black.opacity(0.25))
                    .glassEffect(.regular.tint(.black.opacity(0.45)), in: shape)
                // While music plays, the panel picks up a glow from the album cover
                if let accent = nowPlaying.track?.accent, nowPlaying.track?.isPlaying == true {
                    RadialGradient(colors: [Color(nsColor: accent).opacity(0.35), .clear],
                                   center: .bottomLeading, startRadius: 10, endRadius: 420)
                        .clipShape(shape)
                        .allowsHitTesting(false)
                        .animation(.easeInOut(duration: 0.8), value: accent)
                }
                // Keep the strip at the camera black so it blends into the real notch
                VStack(spacing: 0) {
                    LinearGradient(stops: [.init(color: .black, location: 0),
                                           .init(color: .black, location: 0.75),
                                           .init(color: .black.opacity(0), location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(height: viewModel.notchSize.height + 12)
                    Spacer(minLength: 0)
                }
                .mask(shape)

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

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard settings.shelfEnabled else { return false }
        for provider in providers {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                DispatchQueue.main.async { shelf.add([url]) }
            }
        }
        viewModel.tab = .shelf
        viewModel.setExpanded(true)
        return true
    }
}

// MARK: - Collapsed: persistent content

struct PersistentView: View {
    let persistent: PersistentActivity
    @EnvironmentObject var viewModel: NotchViewModel
    @EnvironmentObject var timer: TimerService

    var body: some View {
        switch persistent {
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
