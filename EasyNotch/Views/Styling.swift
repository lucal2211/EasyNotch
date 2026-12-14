import SwiftUI

/// Actions the views need from the AppKit side.
final class NotchActions: ObservableObject {
    var makeKey: () -> Void = {}
    var openSettings: () -> Void = {}
}

extension View {
    /// A card: Liquid Glass or a subtle dark fill, depending on the panel style.
    @ViewBuilder
    func notchCard(_ style: PanelStyle, radius: CGFloat = 16) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if style == .glass {
            self.glassEffect(.regular, in: shape)
        } else {
            self.background(shape.fill(Color.white.opacity(0.07)))
        }
    }

    /// Liquid Glass capsule behind a group in the top bar (tabs, battery and settings).
    @ViewBuilder
    func barGlass(_ style: PanelStyle) -> some View {
        if style == .glass {
            self.glassEffect(.regular, in: Capsule())
        } else {
            self
        }
    }

    /// Round icon button styling.
    @ViewBuilder
    func notchIconButton(_ style: PanelStyle) -> some View {
        if style == .glass {
            self.buttonStyle(.glass).buttonBorderShape(.circle)
        } else {
            self.buttonStyle(.plain)
        }
    }
}

extension Color {
    static let notchSecondary = Color.white.opacity(0.6)
    static let notchTertiary = Color.white.opacity(0.35)
}

/// Thin progress capsule used by the HUDs and the media player.
struct LevelBar: View {
    var value: Double
    var tint: Color = .white

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.18))
                Capsule().fill(tint)
                    .frame(width: max(0, min(1, value)) * geometry.size.width)
            }
        }
        .frame(height: 5)
        .animation(.easeOut(duration: 0.15), value: value)
    }
}

/// Animated equalizer bars for the collapsed notch while music plays.
struct EqualizerView: View {
    var isPlaying: Bool
    var color: Color = .white

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.12, paused: !isPlaying)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 2) {
                ForEach(0..<4, id: \.self) { index in
                    let phase = sin(t * (5 + Double(index) * 1.7) + Double(index))
                    Capsule()
                        .fill(color)
                        .frame(width: 3, height: isPlaying ? 5 + 9 * abs(phase) : 4)
                }
            }
            .animation(.easeInOut(duration: 0.12), value: t)
        }
        .frame(height: 16)
    }
}
