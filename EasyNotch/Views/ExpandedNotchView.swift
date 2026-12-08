import SwiftUI

struct ExpandedNotchView: View {
    @EnvironmentObject var viewModel: NotchViewModel
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var power: PowerService
    @EnvironmentObject var actions: NotchActions

    private var tabs: [NotchTab] {
        NotchTab.allCases.filter { tab in
            switch tab {
            case .home: return true
            case .shelf: return settings.shelfEnabled
            case .clipboard: return settings.clipboardEnabled
            case .agents: return settings.agentsEnabled
            case .chat: return settings.chatEnabled
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Group {
                switch viewModel.tab {
                case .home: HomeView()
                case .shelf: ShelfView()
                case .clipboard: ClipboardView()
                case .agents: AgentsView()
                case .chat: ChatView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(.horizontal, 22)
            .padding(.top, 8)
            .padding(.bottom, 16)
        }
        .onExitCommand {
            viewModel.isPinned = false
            viewModel.setExpanded(false)
        }
        .onAppear {
            if !tabs.contains(viewModel.tab) { viewModel.tab = .home }
        }
    }

    /// The row next to the camera: tabs on the left, status on the right.
    private var header: some View {
        HStack(spacing: 0) {
            HStack(spacing: 4) {
                ForEach(tabs) { tab in
                    Button {
                        withAnimation(.snappy(duration: 0.2)) { viewModel.tab = tab }
                    } label: {
                        Image(systemName: tab.symbol)
                            .font(.system(size: 12, weight: .semibold))
                            .frame(width: 30, height: 24)
                            .foregroundStyle(viewModel.tab == tab ? .white : .notchTertiary)
                            .background {
                                if viewModel.tab == tab {
                                    Capsule().fill(Color.white.opacity(0.14))
                                }
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(tab.title)
                }
            }
            .padding(.leading, 20)

            Spacer(minLength: viewModel.notchSize.width + 20)

            HStack(spacing: 10) {
                if settings.batteryEnabled && power.hasBattery {
                    HStack(spacing: 4) {
                        Text("\(power.level)%").font(.system(size: 11, weight: .semibold)).monospacedDigit()
                        Image(systemName: batterySymbol)
                            .font(.system(size: 14))
                            .foregroundStyle(power.level <= 20 && !power.isOnAC ? .red : .white)
                    }
                }
                Button { actions.openSettings() } label: {
                    Image(systemName: "gearshape.fill").font(.system(size: 12))
                        .foregroundStyle(Color.notchSecondary)
                }
                .buttonStyle(.plain)
                .help(L("Settings…"))
            }
            .padding(.trailing, 22)
        }
        .frame(height: max(viewModel.notchSize.height, 30))
    }

    private var batterySymbol: String {
        if power.isCharging { return "battery.100percent.bolt" }
        switch power.level {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }
}

// MARK: - Home: media + calendar

struct HomeView: View {
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            if settings.nowPlayingEnabled {
                MediaPlayerView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if settings.calendarEnabled {
                CalendarPanel()
                    .frame(width: settings.nowPlayingEnabled ? 210 : nil)
                    .frame(maxWidth: settings.nowPlayingEnabled ? nil : .infinity, maxHeight: .infinity)
            }
            if !settings.nowPlayingEnabled && !settings.calendarEnabled {
                Text(L("Turn on Now Playing or Calendar in Settings."))
                    .foregroundStyle(Color.notchSecondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

struct MediaPlayerView: View {
    @EnvironmentObject var nowPlaying: NowPlayingService
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        Group {
            if let track = nowPlaying.track {
                player(track)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: nowPlaying.isAvailable ? "music.note" : "exclamationmark.triangle")
                        .font(.system(size: 26))
                        .foregroundStyle(Color.notchTertiary)
                    Text(nowPlaying.isAvailable ? L("Nothing playing") : L("Now Playing is unavailable on this macOS version."))
                        .font(.system(size: 12))
                        .foregroundStyle(Color.notchSecondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(12)
        .notchCard(settings.panelStyle)
    }

    private func player(_ track: NowPlayingService.Track) -> some View {
        HStack(spacing: 14) {
            Button { nowPlaying.openPlayer() } label: {
                Group {
                    if let artwork = track.artwork {
                        Image(nsImage: artwork).resizable().aspectRatio(contentMode: .fill)
                    } else {
                        ZStack {
                            Color.white.opacity(0.1)
                            Image(systemName: "music.note").font(.system(size: 28)).foregroundStyle(Color.notchSecondary)
                        }
                    }
                }
                .frame(width: 96, height: 96)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .scaleEffect(track.isPlaying ? 1 : 0.92)
                .animation(.spring(response: 0.35, dampingFraction: 0.7), value: track.isPlaying)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    Text(track.artist.isEmpty ? track.album : track.artist)
                        .font(.system(size: 12)).foregroundStyle(Color.notchSecondary).lineLimit(1)
                }

                if let duration = track.duration, duration > 0 {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let position = track.position(at: context.date)
                        VStack(spacing: 3) {
                            LevelBar(value: position / duration)
                            HStack {
                                Text(format(position))
                                Spacer()
                                Text("-" + format(max(0, duration - position)))
                            }
                            .font(.system(size: 10).monospacedDigit())
                            .foregroundStyle(Color.notchTertiary)
                        }
                    }
                }

                HStack(spacing: 18) {
                    controlButton("backward.fill", size: 14) { nowPlaying.send(.previousTrack) }
                    controlButton(track.isPlaying ? "pause.fill" : "play.fill", size: 20) {
                        nowPlaying.send(.togglePlayPause)
                    }
                    controlButton("forward.fill", size: 14) { nowPlaying.send(.nextTrack) }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func controlButton(_ symbol: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: size + 16, height: size + 16)
                .contentShape(Rectangle())
        }
        .notchIconButton(settings.panelStyle)
    }

    private func format(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

struct CalendarPanel: View {
    @EnvironmentObject var calendar: CalendarService
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(Date.now.formatted(.dateTime.weekday(.wide)))
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Text(Date.now.formatted(.dateTime.day().month(.abbreviated)))
                    .font(.system(size: 12))
                    .foregroundStyle(.red)
            }

            if calendar.status != .fullAccess {
                Spacer()
                Button(L("Allow Calendar Access")) {
                    if calendar.status == .notDetermined { calendar.requestAccess() } else { Permissions.openCalendarSettings() }
                }
                .controlSize(.small)
                Spacer()
            } else if calendar.events.isEmpty {
                Spacer()
                Text(L("No upcoming events"))
                    .font(.system(size: 12)).foregroundStyle(Color.notchSecondary)
                    .frame(maxWidth: .infinity)
                Spacer()
            } else {
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(calendar.events.prefix(3)) { event in
                        HStack(spacing: 8) {
                            Capsule().fill(Color(nsColor: event.color)).frame(width: 3, height: 28)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(event.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                                Text(timeText(event)).font(.system(size: 10)).foregroundStyle(Color.notchSecondary)
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .padding(12)
        .notchCard(settings.panelStyle)
        .contentShape(Rectangle())
        .onTapGesture { calendar.openCalendar() }
    }

    private func timeText(_ event: CalendarService.Event) -> String {
        let cal = Calendar.current
        let dayPrefix = cal.isDateInToday(event.start) ? "" :
            (cal.isDateInTomorrow(event.start) ? L("Tomorrow") + " " : event.start.formatted(.dateTime.weekday()) + " ")
        if event.isAllDay { return dayPrefix + L("All day") }
        if event.start <= Date() { return LF("Now · until %@", event.end.formatted(date: .omitted, time: .shortened)) }
        return dayPrefix + event.start.formatted(date: .omitted, time: .shortened)
    }
}
