import SwiftUI

struct ExpandedNotchView: View {
    @State private var appeared = false
    @EnvironmentObject var viewModel: NotchViewModel
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var power: PowerService
    @EnvironmentObject var actions: NotchActions
    @EnvironmentObject var plugins: PluginService

    private var tabs: [NotchTab] {
        settings.orderedTabs.filter { tab in
            guard settings.isTabEnabled(tab) else { return false }
            return tab != .plugins || !plugins.plugins.isEmpty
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
                case .tools: ToolsView()
                case .smart: SmartView()
                case .plugins: PluginsView()
                case .agents: AgentsView()
                case .chat: ChatView()
                }
            }
            .id(viewModel.tab)
            .transition(.opacity.animation(.easeOut(duration: 0.12)))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(.horizontal, 22)
            .padding(.top, 8)
            .padding(.bottom, 16)
        }
        .opacity(appeared ? 1 : 0)
        .offset(y: appeared ? 0 : -6)
        .onAppear {
            withAnimation(.easeOut(duration: 0.22).delay(0.06)) { appeared = true }
        }
        .onExitCommand {
            viewModel.isPinned = false
            viewModel.setExpanded(false)
        }
        .onAppear {
            if !tabs.contains(viewModel.tab) { viewModel.tab = .home }
        }
    }

    private func tabGroup(_ group: [NotchTab]) -> some View {
        HStack(spacing: 3) {
            ForEach(group) { tab in
                Button {
                    viewModel.tab = tab
                } label: {
                    Image(systemName: tab.symbol)
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 29, height: 24)
                        .foregroundStyle(viewModel.tab == tab ? Color.white : Color.white.opacity(0.5))
                        .background {
                            if viewModel.tab == tab {
                                Capsule().fill(Color.white.opacity(settings.panelStyle == .glass ? 0.2 : 0.14))
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
                .help(tab.title)
            }
        }
        .padding(3)
        .barGlass(settings.panelStyle)
    }

    /// The row next to the camera: tabs on both sides, status on the right.
    private var header: some View {
        // The camera sits in the middle of this row. Up to five tabs go left of it, the rest
        // right of it next to the status, so no tab ends up hidden behind the notch.
        let left = Array(tabs.prefix(5))
        let right = Array(tabs.dropFirst(5))
        return HStack(spacing: 0) {
            tabGroup(left)
                .padding(.leading, 14)

            Spacer(minLength: viewModel.notchSize.width + 20)

            if !right.isEmpty {
                tabGroup(right)
                    .padding(.trailing, 8)
            }

            HStack(spacing: 10) {
                if settings.batteryEnabled && power.hasBattery {
                    HStack(spacing: 4) {
                        Text("\(power.level)%").font(.system(size: 11, weight: .semibold)).monospacedDigit()
                        Image(systemName: batterySymbol)
                            .font(.system(size: 14))
                            .foregroundStyle(power.level <= 20 && !power.isOnAC ? .red : .white)
                    }
                    .help(power.remainingText ?? "")
                }
                Button { actions.openSettings() } label: {
                    Image(systemName: "gearshape.fill").font(.system(size: 12))
                        .foregroundStyle(Color.notchSecondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("Settings…"))
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .barGlass(settings.panelStyle)
            .padding(.trailing, 14)
        }
        .frame(height: max(viewModel.notchSize.height, 30))
        .padding(.top, 2)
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

struct MediaPlayerView: View {
    @EnvironmentObject var nowPlaying: NowPlayingService
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var lyrics: LyricsService

    var body: some View {
        Group {
            if let track = nowPlaying.track {
                // The cover grows with the card in custom panel sizes (100 pt in the standard size);
                // text and controls keep their size.
                GeometryReader { proxy in
                    let cover = min(max(100, 100 + (proxy.size.height - 200) * 0.9), proxy.size.height - 24, proxy.size.width * 0.4, 320)
                    player(track, k: 1, cover: cover)
                }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: nowPlaying.isAvailable ? "music.note" : "exclamationmark.triangle")
                        .font(.system(size: 26))
                        .foregroundStyle(Color.notchTertiary)
                    Text(nowPlaying.isAvailable ? L("Nothing playing") : L("Now Playing is unavailable on this macOS version."))
                        .font(.callout)
                        .foregroundStyle(Color.notchSecondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(12)
                .notchCard(settings.panelStyle)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    /// Like the Now Playing module in Control Center: the card takes its colours from the cover.
    private func player(_ track: NowPlayingService.Track, k: CGFloat, cover: CGFloat) -> some View {
        let accent = track.accent.map { Color(nsColor: $0) } ?? .white
        let shape = RoundedRectangle(cornerRadius: 18 * min(k, 1.5), style: .continuous)

        return HStack(spacing: 14 + (cover - 100) * 0.1) {
            Button { nowPlaying.openPlayer() } label: {
                artwork(track)
                    .frame(width: cover, height: cover)
                    .clipShape(RoundedRectangle(cornerRadius: 12 * cover / 100, style: .continuous))
                    .shadow(color: accent.opacity(0.55), radius: (track.isPlaying ? 14 : 6) * cover / 100, y: 4)
                    .scaleEffect(track.isPlaying ? 1 : 0.9)
                    .animation(.spring(response: 0.4, dampingFraction: 0.7), value: track.isPlaying)
            }
            .buttonStyle(.plain)
            .help(L("Open player"))

            VStack(alignment: .leading, spacing: 8 * k) {
                VStack(alignment: .leading, spacing: 1 * k) {
                    Text(track.title)
                        .font(.system(size: 13 * k, weight: .semibold))
                        .lineLimit(1)
                    Text(track.artist.isEmpty ? track.album : track.artist)
                        .font(.system(size: 11 * k))
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(1)
                    if settings.lyricsEnabled && !lyrics.lines.isEmpty {
                        TimelineView(.periodic(from: .now, by: 0.5)) { context in
                            let line = lyrics.line(at: track.position(at: context.date)) ?? "♪"
                            Text(line)
                                .font(.system(size: 11 * k, weight: .medium))
                                .foregroundStyle(accent.opacity(0.95))
                                .lineLimit(1)
                                .id(line)
                                .transition(.opacity)
                                .animation(.easeOut(duration: 0.2), value: line)
                        }
                    }
                }

                if let duration = track.duration, duration > 0 {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let position = track.position(at: context.date)
                        VStack(spacing: 3 * k) {
                            LevelBar(value: position / duration, tint: accent)
                                .scaleEffect(y: min(k, 1.6), anchor: .center)
                            HStack {
                                Text(format(position))
                                Spacer()
                                Text("-" + format(max(0, duration - position)))
                            }
                            .font(.system(size: 10 * k).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.55))
                        }
                    }
                }

                HStack(spacing: 14 * k) {
                    modeButton("shuffle", active: track.isShuffling, accent: accent, k: k) { nowPlaying.toggleShuffle() }
                        .opacity(track.shuffleMode == nil ? 0.35 : 1)
                    controlButton("backward.fill", size: 15 * k) { nowPlaying.send(.previousTrack) }
                    controlButton(track.isPlaying ? "pause.fill" : "play.fill", size: 22 * k) {
                        nowPlaying.send(.togglePlayPause)
                    }
                    controlButton("forward.fill", size: 15 * k) { nowPlaying.send(.nextTrack) }
                    modeButton(track.repeatMode == 2 ? "repeat.1" : "repeat",
                               active: (track.repeatMode ?? 1) > 1, accent: accent, k: k) { nowPlaying.cycleRepeat() }
                        .opacity(track.repeatMode == nil ? 0.35 : 1)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(12 * k)
        .background {
            // Blurred cover behind the card, like Control Center and the lock screen
            ZStack {
                if let image = track.artwork {
                    GeometryReader { geometry in
                        Image(nsImage: image)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: geometry.size.width, height: geometry.size.height)
                            .blur(radius: 40)
                            .saturation(1.4)
                            .opacity(0.7)
                            .clipped()
                    }
                }
                LinearGradient(colors: [.black.opacity(0.15), .black.opacity(0.45)], startPoint: .top, endPoint: .bottom)
            }
            .compositingGroup()
            .clipShape(shape)
            // The filled cover is much taller than the card; drawing is clipped, but without this
            // it would still catch clicks far above the card, e.g. on the tab bar.
            .allowsHitTesting(false)
        }
        .glassEffect(.regular.tint(accent.opacity(0.18)), in: shape)
        .animation(.easeInOut(duration: 0.6), value: track.accent)
    }

    @ViewBuilder
    private func artwork(_ track: NowPlayingService.Track) -> some View {
        if let image = track.artwork {
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
        } else {
            ZStack {
                LinearGradient(colors: [.gray.opacity(0.5), .gray.opacity(0.2)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: "music.note").font(.system(size: 30)).foregroundStyle(.white.opacity(0.7))
            }
        }
    }

    private func modeButton(_ symbol: String, active: Bool, accent: Color, k: CGFloat,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11 * k, weight: .bold))
                .foregroundStyle(active ? accent : .white.opacity(0.5))
                .frame(width: 24 * k, height: 24 * k)
                .background(Circle().fill(active ? accent.opacity(0.2) : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func controlButton(_ symbol: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: size + 18, height: size + 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func format(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

struct CalendarPanel: View {
    enum Mode: String { case events, reminders }

    @EnvironmentObject var calendar: CalendarService
    @EnvironmentObject var weather: WeatherService
    @EnvironmentObject var settings: AppSettings
    @AppStorage("homePanelMode") private var mode: Mode = .events
    @EnvironmentObject var viewModel: NotchViewModel
    @EnvironmentObject var actions: NotchActions
    @State private var adding = false
    @State private var draft = ""
    @State private var feedback: String?
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(Date.now.formatted(.dateTime.weekday(.wide)))
                        .font(.system(size: 13, weight: .semibold))
                    Text(Date.now.formatted(.dateTime.day().month(.abbreviated)))
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                }
                Spacer()
                if let current = weather.weather {
                    HStack(spacing: 5) {
                        Image(systemName: current.symbol).symbolRenderingMode(.multicolor)
                        VStack(alignment: .trailing, spacing: 0) {
                            Text("\(Int(current.temperature.rounded()))°").font(.system(size: 13, weight: .semibold))
                            Text("\(Int(current.high.rounded()))° / \(Int(current.low.rounded()))°")
                                .font(.system(size: 9)).foregroundStyle(Color.notchSecondary)
                        }
                    }
                    .help(current.place)
                }
            }

            HStack(spacing: 4) {
                if settings.remindersEnabled {
                    modeButton(.events, L("Events"))
                    modeButton(.reminders, L("Reminders"))
                }
                Spacer(minLength: 0)
                Button {
                    adding.toggle()
                    if adding { beginTyping() }
                } label: {
                    Image(systemName: adding ? "xmark.circle.fill" : "plus.circle.fill")
                        .font(.system(size: 13)).foregroundStyle(Color.notchSecondary)
                }
                .buttonStyle(.plain)
                .help(L("Quick add"))
            }

            if adding {
                TextField(mode == .reminders ? L("Tomorrow 9:00 call dentist") : L("Fri 14:00 study group"), text: $draft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.1)))
                    .focused($typing)
                    .simultaneousGesture(TapGesture().onEnded { beginTyping() })
                    .onSubmit { addDraft() }
                if !draft.isEmpty {
                    let entry = CalendarService.parse(draft)
                    Text(entry.date.map { "→ \(entry.title) · \($0.formatted(date: .abbreviated, time: entry.hasTime ? .shortened : .omitted))" }
                         ?? "→ \(entry.title)")
                        .font(.system(size: 10)).foregroundStyle(Color.notchSecondary).lineLimit(1)
                }
            }
            if let feedback {
                Text(feedback).font(.system(size: 10, weight: .medium)).foregroundStyle(.green).lineLimit(1)
            }

            if mode == .reminders && settings.remindersEnabled {
                remindersList
            } else {
                eventsList
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .notchCard(settings.panelStyle)
        .onAppear { if mode == .reminders { calendar.loadReminders() } }
    }

    private func beginTyping() {
        viewModel.isPinned = true
        actions.makeKey()
        typing = true
    }

    private func addDraft() {
        guard !draft.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        do {
            let text = try calendar.quickAdd(draft, asReminder: mode == .reminders && settings.remindersEnabled)
            feedback = "✓ " + text
            draft = ""
            adding = false
            viewModel.isPinned = false
        } catch {
            feedback = error.localizedDescription
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { feedback = nil }
    }

    private func modeButton(_ value: Mode, _ title: String) -> some View {
        Button {
            mode = value
            if value == .reminders { calendar.startReminders() }
        } label: {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(Capsule().fill(Color.white.opacity(mode == value ? 0.16 : 0)))
                .foregroundStyle(mode == value ? Color.white : Color.notchSecondary)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var eventsList: some View {
        if calendar.status != .fullAccess {
            Button(L("Allow Calendar Access")) {
                if calendar.status == .notDetermined { calendar.requestAccess() } else { Permissions.openCalendarSettings() }
            }
            .controlSize(.small)
        } else if calendar.events.isEmpty {
            Text(L("No upcoming events"))
                .font(.system(size: 12)).foregroundStyle(Color.notchSecondary)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(calendar.events.prefix(adding ? 2 : 3)) { event in
                    HStack(spacing: 8) {
                        Capsule().fill(Color(nsColor: event.color)).frame(width: 3, height: 26)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(event.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                            Text(timeText(event)).font(.system(size: 10)).foregroundStyle(Color.notchSecondary)
                        }
                        Spacer(minLength: 4)
                        if let meeting = event.meetingURL {
                            Button { NSWorkspace.shared.open(meeting) } label: {
                                Label(L("Join"), systemImage: "video.fill").labelStyle(.titleAndIcon)
                            }
                            .buttonStyle(.glassProminent).tint(.green).controlSize(.mini)
                            .help(meeting.host ?? "")
                        }
                    }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { calendar.openCalendar() }
        }
    }

    @ViewBuilder
    private var remindersList: some View {
        if calendar.reminderStatus != .fullAccess {
            Button(L("Allow Reminders Access")) {
                if calendar.reminderStatus == .notDetermined { calendar.requestReminderAccess() } else { calendar.openReminders() }
            }
            .controlSize(.small)
        } else if calendar.reminders.isEmpty {
            Text(L("All done 🎉")).font(.system(size: 12)).foregroundStyle(Color.notchSecondary)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(calendar.reminders.prefix(4)) { reminder in
                    HStack(spacing: 8) {
                        Button { withAnimation { calendar.complete(reminder) } } label: {
                            Image(systemName: "circle").foregroundStyle(Color(nsColor: reminder.color))
                        }
                        .buttonStyle(.plain)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(reminder.title).font(.system(size: 12)).lineLimit(1)
                            if let due = reminder.due {
                                Text(due.formatted(.relative(presentation: .named)))
                                    .font(.system(size: 9))
                                    .foregroundStyle(due < Date() ? .red : Color.notchSecondary)
                            }
                        }
                    }
                }
            }
        }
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
