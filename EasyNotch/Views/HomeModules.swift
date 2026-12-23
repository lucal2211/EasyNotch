import SwiftUI

/// Building blocks of the Home tab. Which ones appear, and in which order, is set in
/// Settings → Tabs. The music player takes the free space, the others have a fixed width.
enum HomeModule: String, CaseIterable, Identifiable {
    case music, calendar, todos, focus, system, devices, deadlines

    var id: String { rawValue }

    var title: String {
        switch self {
        case .music: return L("Music")
        case .calendar: return L("Calendar & Weather")
        case .todos: return L("To-dos")
        case .focus: return L("Focus")
        case .system: return L("System")
        case .devices: return L("Devices")
        case .deadlines: return L("Deadlines")
        }
    }

    var symbol: String {
        switch self {
        case .music: return "music.note"
        case .calendar: return "calendar"
        case .todos: return "checklist"
        case .focus: return "brain.head.profile"
        case .system: return "cpu"
        case .devices: return "airpodspro"
        case .deadlines: return "flag.checkered"
        }
    }

    /// Width chosen by dragging the handle between modules, or the default.
    var width: CGFloat {
        if let custom = AppSettings.shared.homeModuleWidths[rawValue] { return CGFloat(custom) }
        return defaultWidth
    }

    var defaultWidth: CGFloat {
        switch self {
        case .music: return 300
        case .calendar: return 230
        case .todos: return 210
        case .focus: return 150
        case .system: return 170
        case .devices: return 200
        case .deadlines: return 210
        }
    }

    static let defaultOrder: [HomeModule] = [.music, .calendar]
}

struct HomeView: View {
    @EnvironmentObject var settings: AppSettings

    private var modules: [HomeModule] {
        settings.homeModules.compactMap(HomeModule.init(rawValue:)).filter { module in
            switch module {
            case .music: return settings.nowPlayingEnabled
            case .calendar: return settings.calendarEnabled
            default: return true
            }
        }
    }

    var body: some View {
        let list = modules
        // One module fills the remaining width: the player if it's there, otherwise the first
        let flexible = list.contains(.music) ? HomeModule.music : list.first
        GeometryReader { geometry in
            let widths = Self.widths(for: list, flexible: flexible, available: geometry.size.width,
                                     dividers: settings.homeDividers)
            HStack(alignment: .top, spacing: 0) {
                ForEach(Array(list.enumerated()), id: \.element) { index, module in
                    if index > 0 {
                        ModuleResizeHandle(left: list[index - 1], right: module, flexible: flexible,
                                           widths: widths, showsLine: settings.homeDividers,
                                           width: Self.gap(dividers: settings.homeDividers),
                                           maximum: geometry.size.width)
                    }
                    view(for: module)
                        .frame(width: widths[module], alignment: .top)
                        .frame(maxHeight: .infinity, alignment: .top)
                }
                if list.isEmpty {
                    Text(L("Choose what the Home tab shows in Settings → Tabs."))
                        .foregroundStyle(Color.notchSecondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }

    private static let spacing: CGFloat = 14

    /// Space between two modules; the resize handle sits in it.
    static func gap(dividers: Bool) -> CGFloat { dividers ? spacing * 2 + 1 : spacing }

    /// Fixed modules get their width; the flexible one gets the rest. If that leaves it less
    /// than its own width, all fixed modules shrink by the same factor.
    static func widths(for list: [HomeModule], flexible: HomeModule?, available: CGFloat,
                       dividers: Bool) -> [HomeModule: CGFloat] {
        guard !list.isEmpty else { return [:] }
        let gaps = CGFloat(list.count - 1) * gap(dividers: dividers)
        let content = max(0, available - gaps)
        let fixed = list.filter { $0 != flexible }
        let fixedTotal = fixed.reduce(0) { $0 + $1.width }
        let flexMinimum = flexible.map { min($0.width, content * 0.4) } ?? 0
        let factor = fixedTotal > 0 ? min(1, (content - flexMinimum) / fixedTotal) : 1
        var result: [HomeModule: CGFloat] = [:]
        for module in fixed { result[module] = (module.width * factor).rounded(.down) }
        if let flexible {
            result[flexible] = max(0, content - fixed.reduce(0) { $0 + (result[$1] ?? 0) })
        }
        return result
    }

    @ViewBuilder
    private func view(for module: HomeModule) -> some View {
        switch module {
        case .music: MediaPlayerView()
        case .calendar: CalendarPanel()
        case .todos: TodoModule()
        case .focus: FocusModule()
        case .system: SystemModule()
        case .devices: DevicesModule()
        case .deadlines: DeadlinesModule()
        }
    }
}

// MARK: - To-dos

struct TodoModule: View {
    @EnvironmentObject var todos: TodoStore
    @EnvironmentObject var viewModel: NotchViewModel
    @EnvironmentObject var actions: NotchActions
    @EnvironmentObject var settings: AppSettings
    @State private var draft = ""
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(L("To-dos")).font(.system(size: 13, weight: .semibold))
                Text("\(todos.openCount)").font(.system(size: 11)).foregroundStyle(Color.notchTertiary)
                Spacer()
                if todos.todos.contains(where: \.isDone) {
                    Button(L("Clear done")) { withAnimation { todos.clearDone() } }
                        .buttonStyle(.plain).font(.system(size: 10)).foregroundStyle(Color.notchSecondary)
                }
            }
            HStack(spacing: 6) {
                Image(systemName: "plus.circle.fill").foregroundStyle(Color.notchSecondary)
                TextField(L("New to-do"), text: $draft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .focused($typing)
                    .onSubmit {
                        withAnimation { todos.add(draft) }
                        draft = ""
                    }
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.08)))
            .contentShape(Rectangle())
            .simultaneousGesture(TapGesture().onEnded {
                viewModel.isPinned = true
                actions.makeKey()
                typing = true
            })

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(todos.todos) { todo in
                        HStack(spacing: 7) {
                            Button { withAnimation(.snappy) { todos.toggle(todo) } } label: {
                                Image(systemName: todo.isDone ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(todo.isDone ? Color.green : Color.notchSecondary)
                            }
                            .buttonStyle(.plain)
                            Text(todo.text)
                                .font(.system(size: 12))
                                .strikethrough(todo.isDone)
                                .foregroundStyle(todo.isDone ? Color.notchTertiary : .white)
                                .lineLimit(2)
                            Spacer(minLength: 0)
                        }
                        .contextMenu {
                            Button(L("Delete")) { withAnimation { todos.remove(todo) } }
                        }
                    }
                }
            }
            if todos.todos.isEmpty {
                Text(L("Nothing to do 🎉")).font(.system(size: 11)).foregroundStyle(Color.notchTertiary)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .notchCard(settings.panelStyle)
        .onDisappear {
            if typing { viewModel.isPinned = false }
        }
    }
}

// MARK: - Focus

struct FocusModule: View {
    @EnvironmentObject var focus: FocusService
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        let tint: Color = focus.phase?.isBreak == true ? .green : .red
        VStack(spacing: 8) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                ZStack {
                    Circle().stroke(Color.white.opacity(0.12), lineWidth: 5)
                    Circle().trim(from: 0, to: focus.isActive ? focus.progress(at: context.date) : 0)
                        .stroke(tint, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Text(focus.isActive ? focus.display(at: context.date) : "\(settings.focusWorkMinutes):00")
                            .font(.system(size: 17, weight: .semibold).monospacedDigit())
                        Text(focus.phase?.title ?? L("Focus"))
                            .font(.system(size: 9)).foregroundStyle(Color.notchSecondary)
                    }
                }
                .frame(width: 92, height: 92)
            }
            HStack(spacing: 6) {
                if focus.isActive {
                    Button { focus.togglePause() } label: { Image(systemName: focus.isPaused ? "play.fill" : "pause.fill") }
                    Button { focus.stop() } label: { Image(systemName: "stop.fill") }
                } else {
                    Button { focus.start() } label: { Label(L("Start"), systemImage: "play.fill") }
                }
            }
            .buttonStyle(.glass).controlSize(.small)
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .notchCard(settings.panelStyle)
    }
}

// MARK: - System

struct SystemModule: View {
    @EnvironmentObject var stats: SystemStatsService
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        let s = stats.stats
        VStack(alignment: .leading, spacing: 9) {
            row(L("CPU"), s.cpu, "\(Int((s.cpu * 100).rounded())) %")
            row(L("Memory"), s.memoryTotal > 0 ? s.memoryUsed / s.memoryTotal : 0,
                SystemStatsService.bytes(s.memoryUsed))
            row(L("Disk"), s.diskTotal > 0 ? 1 - s.diskFree / s.diskTotal : 0,
                LF("%@ free", SystemStatsService.bytes(s.diskFree)))
            HStack {
                Label(SystemStatsService.rate(s.download), systemImage: "arrow.down").lineLimit(1)
                Spacer(minLength: 4)
                Label(SystemStatsService.rate(s.upload), systemImage: "arrow.up").lineLimit(1)
            }
            .minimumScaleFactor(0.7)
            .font(.system(size: 10).monospacedDigit())
            .foregroundStyle(Color.notchSecondary)
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .notchCard(settings.panelStyle)
        .onAppear { stats.start() }
        .onDisappear { stats.stop() }
    }

    private func row(_ title: String, _ value: Double, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 4)
                Text(text).font(.system(size: 10).monospacedDigit()).foregroundStyle(Color.notchSecondary)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            LevelBar(value: value, tint: value > 0.85 ? .red : .white)
        }
    }
}

// MARK: - Devices

struct DevicesModule: View {
    @EnvironmentObject var batteries: DeviceBatteryService
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L("Devices")).font(.system(size: 13, weight: .semibold))
                Spacer()
                if batteries.isLoading { ProgressView().controlSize(.mini) }
            }
            if batteries.devices.isEmpty && !batteries.isLoading {
                Text(L("No Bluetooth devices with a battery connected."))
                    .font(.system(size: 11)).foregroundStyle(Color.notchTertiary)
            }
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(batteries.devices) { device in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Image(systemName: device.symbol).font(.system(size: 12)).frame(width: 18)
                                Text(device.name).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                            }
                            HStack(spacing: 8) {
                                ForEach(device.levels, id: \.self) { level in
                                    HStack(spacing: 3) {
                                        if !level.label.isEmpty {
                                            Text(level.label).font(.system(size: 9)).foregroundStyle(Color.notchTertiary)
                                        }
                                        Text("\(level.percent)%")
                                            .font(.system(size: 10, weight: .medium).monospacedDigit())
                                            .foregroundStyle(level.percent <= 15 ? .red : .white)
                                    }
                                }
                            }
                            .padding(.leading, 24)
                        }
                    }
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .notchCard(settings.panelStyle)
        .onAppear { batteries.start() }
        .onDisappear { batteries.stop() }
        .onTapGesture { batteries.refresh() }
    }
}

// MARK: - Deadlines

/// Due dates from one calendar (e.g. Moodle) with a countdown, most urgent first.
struct DeadlinesModule: View {
    @EnvironmentObject var calendar: CalendarService
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var actions: NotchActions

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(L("Deadlines"), systemImage: "flag.checkered")
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.notchSecondary)
                Spacer()
            }
            if settings.deadlinesCalendar.isEmpty {
                Text(L("Choose a calendar with due dates in Settings → Calendar & Weather, e.g. your subscribed Moodle calendar."))
                    .font(.system(size: 11)).foregroundStyle(Color.notchSecondary)
                Button(L("Open Settings")) { actions.openSettings() }.controlSize(.small)
            } else if calendar.deadlines.isEmpty {
                Text(L("Nothing due in the next four weeks."))
                    .font(.system(size: 11)).foregroundStyle(Color.notchSecondary)
            } else {
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(calendar.deadlines.prefix(5)) { deadline in
                            row(deadline, now: context.date)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func row(_ deadline: CalendarService.Event, now: Date) -> some View {
        let due = deadline.isAllDay ? deadline.end : deadline.start
        let left = due.timeIntervalSince(now)
        let tint: Color = left < 86_400 ? .red : left < 3 * 86_400 ? .orange : .white
        return HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 1.5).fill(Color(nsColor: deadline.color)).frame(width: 3, height: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(deadline.title).font(.system(size: 11, weight: .medium)).lineLimit(1)
                Text(due.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()))
                    .font(.system(size: 9)).foregroundStyle(Color.notchTertiary)
            }
            Spacer(minLength: 4)
            Text(Self.countdown(left))
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .foregroundStyle(tint)
        }
    }

    /// "3 d", "5 h", "40 min".
    static func countdown(_ seconds: TimeInterval) -> String {
        if seconds >= 2 * 86_400 { return "\(Int(seconds / 86_400)) d" }
        if seconds >= 3600 { return "\(Int(seconds / 3600)) h" }
        return "\(max(0, Int(seconds / 60))) min"
    }
}

/// Sits between two Home modules: drag it to change their widths (the fixed one of the two changes,
/// the flexible one takes up the rest). Double-click resets both. Shows a small pill on hover,
/// like the divider of Split View on the iPad.
struct ModuleResizeHandle: View {
    let left: HomeModule
    let right: HomeModule
    let flexible: HomeModule?
    let widths: [HomeModule: CGFloat]
    let showsLine: Bool
    let width: CGFloat
    let maximum: CGFloat

    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var viewModel: NotchViewModel
    @State private var isHovering = false
    @State private var start: (module: HomeModule, width: CGFloat, mouse: CGFloat)?

    var body: some View {
        let active = isHovering || start != nil
        ZStack {
            if showsLine {
                Rectangle().fill(Color.white.opacity(0.12)).frame(width: 1)
            }
            Capsule()
                .fill(Color.white.opacity(active ? 0.7 : 0))
                .frame(width: 4, height: 34)
        }
        .frame(width: width)
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .animation(.easeOut(duration: 0.12), value: active)
        .onHover { hovering in
            guard hovering != isHovering else { return }
            isHovering = hovering
            if hovering { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
        }
        .gesture(
            DragGesture(minimumDistance: 1)
                .onChanged { _ in
                    let mouse = NSEvent.mouseLocation.x
                    if start == nil {
                        // Resize the fixed module of the two; the flexible one follows
                        let module = left != flexible ? left : right
                        start = (module, widths[module] ?? module.width, mouse)
                        viewModel.isResizing = true
                    }
                    guard let start else { return }
                    let delta = mouse - start.mouse
                    let proposed = start.module == left ? start.width + delta : start.width - delta
                    let limit = max(140, maximum * 0.7)
                    let clamped = min(max(proposed, 110), limit).rounded()
                    var stored = settings.homeModuleWidths
                    if stored[start.module.rawValue] != Double(clamped) {
                        stored[start.module.rawValue] = Double(clamped)
                        settings.homeModuleWidths = stored
                    }
                }
                .onEnded { _ in
                    start = nil
                    viewModel.isResizing = false
                }
        )
        .onTapGesture(count: 2) {
            var stored = settings.homeModuleWidths
            stored.removeValue(forKey: left.rawValue)
            stored.removeValue(forKey: right.rawValue)
            settings.homeModuleWidths = stored
        }
        .help(L("Drag to change the widths. Double-click to reset."))
    }
}
