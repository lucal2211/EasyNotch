import SwiftUI

// MARK: - Focus (Pomodoro)

struct FocusPanel: View {
    @EnvironmentObject var focus: FocusService
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        HStack(alignment: .center, spacing: 22) {
            let tint: Color = focus.phase?.isBreak == true ? .green : .red
            TimelineView(.periodic(from: .now, by: 1)) { context in
                ZStack {
                    Circle().stroke(Color.white.opacity(0.12), lineWidth: 7)
                    Circle().trim(from: 0, to: focus.isActive ? focus.progress(at: context.date) : 0)
                        .stroke(tint, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 1), value: focus.progress(at: context.date))
                    VStack(spacing: 2) {
                        Text(focus.isActive ? focus.display(at: context.date) : "\(settings.focusWorkMinutes):00")
                            .font(.system(size: 24, weight: .semibold).monospacedDigit())
                        Text(focus.phase?.title ?? L("Focus"))
                            .font(.system(size: 10, weight: .medium)).foregroundStyle(Color.notchSecondary)
                    }
                }
                .frame(width: 118, height: 118)
            }

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 5) {
                    ForEach(0..<max(1, settings.focusSessionsBeforeLongBreak), id: \.self) { index in
                        Circle()
                            .fill(index < focus.completedInCycle ? Color.red : Color.white.opacity(0.18))
                            .frame(width: 8, height: 8)
                    }
                    Text(LF("%d today", focus.completedToday))
                        .font(.system(size: 11)).foregroundStyle(Color.notchSecondary).padding(.leading, 6)
                }

                if focus.isActive {
                    HStack(spacing: 8) {
                        Button(focus.isPaused ? L("Resume") : L("Pause")) { focus.togglePause() }
                        Button(L("Skip")) { focus.skip() }
                        Button(L("Stop"), role: .destructive) { focus.stop() }
                    }
                    .buttonStyle(.glass).controlSize(.small)
                } else {
                    Button { focus.start() } label: {
                        Label(L("Start focus"), systemImage: "play.fill")
                    }
                    .buttonStyle(.glassProminent).tint(.red).controlSize(.regular)
                }

                if !settings.focusSubjects.isEmpty {
                    Picker(L("Subject"), selection: $focus.subject) {
                        Text(L("No subject")).tag("")
                        ForEach(settings.focusSubjects, id: \.self) { Text($0).tag($0) }
                    }
                    .controlSize(.small).frame(maxWidth: 220)
                }

                Text(LF("%d min focus · %d min break · long break after %d",
                        settings.focusWorkMinutes, settings.focusShortBreakMinutes, settings.focusSessionsBeforeLongBreak))
                    .font(.system(size: 10)).foregroundStyle(Color.notchTertiary)
            }
            Spacer(minLength: 0)
            if !focus.weekMinutes.isEmpty {
                FocusWeekView(minutes: focus.weekMinutes)
            }
        }
        .frame(maxHeight: .infinity)
    }
}

/// This week's focus time per subject as small bars.
struct FocusWeekView: View {
    let minutes: [String: Int]

    var body: some View {
        let sorted = minutes.sorted { $0.value > $1.value }.prefix(5)
        let top = max(1, sorted.first?.value ?? 1)
        VStack(alignment: .leading, spacing: 5) {
            Text(LF("This week · %@", Self.hours(minutes.values.reduce(0, +))))
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.notchSecondary)
            ForEach(Array(sorted), id: \.key) { subject, value in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(subject).lineLimit(1)
                        Spacer()
                        Text(Self.hours(value)).monospacedDigit().foregroundStyle(Color.notchSecondary)
                    }
                    .font(.system(size: 10))
                    GeometryReader { proxy in
                        Capsule().fill(Color.red.opacity(0.8))
                            .frame(width: max(4, proxy.size.width * CGFloat(value) / CGFloat(top)))
                    }
                    .frame(height: 4)
                }
            }
        }
        .frame(width: 170)
    }

    static func hours(_ minutes: Int) -> String {
        minutes >= 60 ? String(format: "%d h %02d", minutes / 60, minutes % 60) : "\(minutes) min"
    }
}

// MARK: - Notes

/// Notes and to-dos share a section in the Tools tab.
struct NotesSection: View {
    @AppStorage("notesMode") private var mode = "notes"

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("", selection: $mode) {
                Text(L("Notes")).tag("notes")
                Text(L("To-dos")).tag("todos")
            }
            .pickerStyle(.segmented).labelsHidden().controlSize(.small).frame(width: 180)
            if mode == "todos" {
                TodoModule()
            } else {
                NotesPanel()
            }
        }
    }
}

struct NotesPanel: View {
    @EnvironmentObject var notes: NotesStore
    @EnvironmentObject var viewModel: NotchViewModel
    @EnvironmentObject var actions: NotchActions
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextEditor(text: $notes.text)
                .font(.system(size: 12))
                .scrollContentBackground(.hidden)
                .focused($focused)
                .overlay(alignment: .topLeading) {
                    if notes.text.isEmpty {
                        Text(L("Write something down…"))
                            .font(.system(size: 12)).foregroundStyle(Color.notchTertiary)
                            .padding(.leading, 5).allowsHitTesting(false)
                    }
                }
                .simultaneousGesture(TapGesture().onEnded { beginTyping() })
            HStack(spacing: 8) {
                Button { notes.sendToAppleNotes() } label: { Label(L("To Notes"), systemImage: "note.text.badge.plus") }
                Button { notes.copy() } label: { Label(L("Copy"), systemImage: "doc.on.doc") }
                Button { notes.clear() } label: { Label(L("Clear"), systemImage: "trash") }
                Spacer()
                if let message = notes.message {
                    Text(message).font(.system(size: 10, weight: .medium)).foregroundStyle(.green)
                }
            }
            .buttonStyle(.glass).controlSize(.small)
            .disabled(notes.text.isEmpty)
        }
        .onDisappear {
            if focused { viewModel.isPinned = false }
        }
    }

    private func beginTyping() {
        viewModel.isPinned = true
        actions.makeKey()
        focused = true
    }
}

// MARK: - Recording: screen, captions, lectures

struct RecordPanel: View {
    @EnvironmentObject var viewModel: NotchViewModel
    @EnvironmentObject var chat: ChatService
    @EnvironmentObject var recorder: ScreenRecorder
    @EnvironmentObject var transcription: TranscriptionService
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var shelf: ShelfStore
    @State private var source: TranscriptionService.Source = .system

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text(L("Screen recording")).font(.system(size: 12, weight: .semibold))
                Button {
                    recorder.toggle(microphone: settings.screenRecordMicrophone)
                } label: {
                    if recorder.isRecording {
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            Label(LF("Stop %@", recorder.elapsed(at: context.date)), systemImage: "stop.fill")
                                .monospacedDigit()
                        }
                    } else {
                        Label(L("Record screen"), systemImage: "record.circle")
                    }
                }
                .buttonStyle(.glass).controlSize(.small)
                .tint(recorder.isRecording ? .red : nil)
                Toggle(L("With microphone"), isOn: $settings.screenRecordMicrophone)
                    .toggleStyle(.switch).controlSize(.mini).font(.system(size: 11))
                    .disabled(recorder.isRecording)
                if let last = recorder.lastRecording, !recorder.isRecording {
                    Button { NSWorkspace.shared.activateFileViewerSelecting([last]) } label: {
                        Label(last.deletingPathExtension().lastPathComponent, systemImage: "film")
                            .lineLimit(1).truncationMode(.middle)
                    }
                    .buttonStyle(.plain).font(.system(size: 10)).foregroundStyle(Color.notchSecondary)
                }
                if let error = recorder.error {
                    Text(error).font(.system(size: 10)).foregroundStyle(.orange).lineLimit(3)
                }
            }
            .frame(width: 160, alignment: .leading)

            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text(L("Transcribe")).font(.system(size: 12, weight: .semibold))
                    Spacer()
                    Picker("", selection: $source) {
                        ForEach(TranscriptionService.Source.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().controlSize(.mini).frame(width: 170)
                    .disabled(transcription.isRunning)
                }

                if transcription.isRunning {
                    HStack(spacing: 8) {
                        Button(L("Stop"), role: .destructive) { transcription.stop() }
                            .buttonStyle(.glass).controlSize(.small)
                        if transcription.mode == .lecture {
                            Circle().fill(.red).frame(width: 7, height: 7)
                        }
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            Text(transcription.elapsed(at: context.date))
                                .font(.system(size: 11).monospacedDigit()).foregroundStyle(Color.notchSecondary)
                        }
                        Spacer()
                        Button(L("Copy")) { transcription.copyTranscript() }.buttonStyle(.plain)
                            .font(.system(size: 11)).foregroundStyle(Color.notchSecondary)
                    }
                    Text(transcription.caption.isEmpty ? L("Listening…") : transcription.caption)
                        .font(.system(size: 11)).foregroundStyle(Color.notchSecondary).lineLimit(3)
                } else {
                    HStack(spacing: 8) {
                        Button { transcription.start(.captions, source: source) } label: {
                            Label(L("Live captions"), systemImage: "captions.bubble")
                        }
                        Button { transcription.start(.lecture, source: source) } label: {
                            Label(L("Record lecture"), systemImage: "waveform.badge.mic")
                        }
                    }
                    .buttonStyle(.glass).controlSize(.small)
                    .disabled(transcription.isPreparing)
                    if transcription.isPreparing {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.mini)
                            Text(L("Preparing speech recognition…")).font(.system(size: 10)).foregroundStyle(Color.notchSecondary)
                        }
                    }
                }

                if let error = transcription.error {
                    Text(error).font(.system(size: 10)).foregroundStyle(.orange).lineLimit(2)
                }

                if !transcription.recordings.isEmpty && !transcription.isRunning {
                    VStack(spacing: 2) {
                        ForEach(transcription.recordings.prefix(2)) { recording in
                            recordingRow(recording)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func recordingRow(_ recording: TranscriptionService.Recording) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "waveform").foregroundStyle(Color.notchSecondary)
            Text(recording.audio.deletingPathExtension().lastPathComponent).lineLimit(1).truncationMode(.middle)
            Spacer()
            if transcription.summarizing.contains(recording.audio) {
                ProgressView().controlSize(.mini)
            } else if let summary = recording.summary {
                Button(L("Summary")) { NSWorkspace.shared.open(summary) }
            } else if recording.transcript != nil && chat.hasAPIKey {
                Button(L("Summarize")) { transcription.summarize(recording) }
            }
            if recording.transcript != nil {
                Button {
                    if transcription.openInClaude(recording) {
                        viewModel.isPinned = false
                        viewModel.setExpanded(false)
                        viewModel.show(.hint(symbol: "doc.on.clipboard", text: L("Paste with ⌘V"), tint: .green), for: 4)
                    }
                } label: {
                    Label(L("Claude"), systemImage: "arrow.up.forward.app")
                }
                .help(L("Copy the transcript and open Claude to summarize it with your subscription"))
            }
            Button { NSWorkspace.shared.activateFileViewerSelecting([recording.audio]) } label: {
                Image(systemName: "folder")
            }
        }
        .buttonStyle(.plain)
        .font(.system(size: 10))
        .padding(.horizontal, 6).padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.06)))
    }
}

// MARK: - Per-app volume

struct AppVolumeList: View {
    @EnvironmentObject var appVolume: AppVolumeService

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(L("Apps")).font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.notchSecondary)
                Spacer()
                if !appVolume.volumes.isEmpty {
                    Button(L("Reset")) { appVolume.reset() }.buttonStyle(.plain)
                        .font(.system(size: 10)).foregroundStyle(Color.notchSecondary)
                }
            }
            if appVolume.apps.isEmpty {
                Text(L("Apps that play sound show up here."))
                    .font(.system(size: 11)).foregroundStyle(Color.notchTertiary)
            }
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 6) {
                    ForEach(appVolume.apps) { app in
                        HStack(spacing: 8) {
                            Image(nsImage: app.icon).resizable().frame(width: 18, height: 18)
                                .opacity(app.isPlaying ? 1 : 0.5)
                            Slider(value: Binding(get: { Double(appVolume.volume(for: app)) },
                                                  set: { appVolume.setVolume(Float($0), for: app) }), in: 0...1)
                                .controlSize(.mini)
                            Text("\(Int((appVolume.volume(for: app) * 100).rounded()))")
                                .font(.system(size: 10).monospacedDigit()).foregroundStyle(Color.notchSecondary)
                                .frame(width: 24, alignment: .trailing)
                        }
                        .help(app.name)
                    }
                }
            }
            if let error = appVolume.error {
                Text(error).font(.system(size: 10)).foregroundStyle(.orange).lineLimit(2)
            }
        }
        .onAppear { appVolume.start() }
        .onDisappear { appVolume.stopIfIdle() }
    }
}

// MARK: - Color picker

struct ColorPickerRow: View {
    @EnvironmentObject var colors: ColorPickerService
    @EnvironmentObject var viewModel: NotchViewModel
    @State private var copied: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Button {
                    viewModel.isPinned = false
                    viewModel.setExpanded(false)
                    colors.pick { color in
                        guard let color else { return }
                        viewModel.show(.hint(symbol: "eyedropper.full", text: color.hexString, tint: .white), for: 2.5)
                    }
                } label: {
                    Label(L("Pick color"), systemImage: "eyedropper")
                }
                .buttonStyle(.glass).controlSize(.small)
                if let copied {
                    Text(LF("%@ copied", copied)).font(.system(size: 10)).foregroundStyle(.green)
                }
            }
            HStack(spacing: 5) {
                ForEach(colors.recent.prefix(8), id: \.hexString) { color in
                    Button {
                        colors.copy(color)
                        copied = color.hexString
                    } label: {
                        RoundedRectangle(cornerRadius: 4).fill(Color(nsColor: color))
                            .frame(width: 18, height: 18)
                            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.white.opacity(0.25), lineWidth: 0.5))
                    }
                    .buttonStyle(.plain)
                    .help(color.hexString)
                    .contextMenu {
                        Button(L("Copy as Hex")) { colors.copy(color, format: .hex) }
                        Button(L("Copy as RGB")) { colors.copy(color, format: .rgb) }
                    }
                }
            }
        }
    }
}

// MARK: - Calculator

struct CalculatorPanel: View {
    @EnvironmentObject var viewModel: NotchViewModel
    @EnvironmentObject var actions: NotchActions
    @AppStorage("calculatorInput") private var input = ""
    @State private var history: [String] = []
    @State private var copied = false
    @FocusState private var typing: Bool

    var body: some View {
        let result = Calculator.evaluate(input)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "equal.circle.fill").foregroundStyle(Color.notchSecondary)
                TextField(L("12 bar in psi · (3+4)*2^3 · sqrt(2)"), text: $input)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15, design: .monospaced))
                    .focused($typing)
                    .onSubmit { commit(result) }
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.08)))
            .contentShape(Rectangle())
            .simultaneousGesture(TapGesture().onEnded {
                viewModel.isPinned = true
                actions.makeKey()
                typing = true
            })

            HStack {
                Text(result.map(Calculator.format) ?? (input.isEmpty ? " " : "–"))
                    .font(.system(size: 26, weight: .semibold).monospacedDigit())
                    .textSelection(.enabled)
                    .lineLimit(1).minimumScaleFactor(0.5)
                Spacer()
                if result != nil {
                    Button(copied ? L("Copied") : L("Copy")) { commit(result) }
                        .buttonStyle(.glass).controlSize(.small)
                }
            }

            if !history.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(history, id: \.self) { line in
                        Text(line).font(.system(size: 11, design: .monospaced)).foregroundStyle(Color.notchTertiary)
                            .lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 0)
            Text(L("Units: length, mass, time, temperature, volume, area, speed, pressure, force, torque, power, energy, angle, data. Press Return to copy."))
                .font(.system(size: 9)).foregroundStyle(Color.notchTertiary)
        }
        .onDisappear { if typing { viewModel.isPinned = false } }
    }

    private func commit(_ result: Calculator.Result?) {
        guard let result else { return }
        let text = Calculator.format(result)
        // Copy the number alone so it can be pasted into other apps
        let plain = result.unit.map { text.replacingOccurrences(of: " " + $0, with: "") } ?? text
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(plain, forType: .string)
        history.insert("\(input) = \(text)", at: 0)
        if history.count > 3 { history.removeLast() }
        copied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
    }
}

// MARK: - Quick toggles

struct TogglesPanel: View {
    @EnvironmentObject var toggles: QuickToggles
    @EnvironmentObject var settings: AppSettings
    private let columns = [GridItem(.adaptive(minimum: 104, maximum: 160), spacing: 8)]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(QuickToggles.Toggle.allCases) { item in
                    let on = toggles.isOn(item)
                    Button { toggles.toggle(item) } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Image(systemName: item.symbol(on: on))
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(on ? Color.black : Color.white)
                                .frame(width: 28, height: 28)
                                .background(Circle().fill(on ? Color.white : Color.white.opacity(0.12)))
                            Text(item.title).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                            Text(on ? L("On") : L("Off")).font(.system(size: 10)).foregroundStyle(Color.notchSecondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(9)
                        .notchCard(settings.panelStyle, radius: 14)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack(spacing: 8) {
                ForEach(QuickToggles.Action.allCases) { action in
                    Button { toggles.perform(action) } label: {
                        Label(action.title, systemImage: action.symbol)
                    }
                }
                Spacer()
                if let message = toggles.message {
                    Text(message).font(.system(size: 10)).foregroundStyle(Color.notchSecondary).lineLimit(1)
                }
            }
            .buttonStyle(.glass).controlSize(.small)
        }
        .onAppear { toggles.refresh() }
    }
}

// MARK: - Show timer

struct ShowTimerPanel: View {
    @EnvironmentObject var show: ShowTimerService
    @State private var label = ""
    @State private var until = Calendar.current.date(byAdding: .minute, value: 30, to: Date()) ?? Date()

    var body: some View {
        if show.isActive {
            running
        } else {
            setup
        }
    }

    private var running: some View {
        HStack(alignment: .center, spacing: 18) {
            TimelineView(.periodic(from: .now, by: 0.25)) { context in
                VStack(alignment: .leading, spacing: 2) {
                    Text(show.label.isEmpty ? L("Show timer") : show.label)
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.notchSecondary).lineLimit(1)
                    Text(show.display(at: context.date))
                        .font(.system(size: 44, weight: .bold).monospacedDigit())
                        .foregroundStyle(show.level(at: context.date).color)
                    if show.level(at: context.date) == .overtime {
                        Text(L("Overtime")).font(.system(size: 11, weight: .semibold)).foregroundStyle(.red)
                    }
                }
            }
            .frame(minWidth: 180, alignment: .leading)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Button("−1′") { show.add(minutes: -1) }
                    Button("+1′") { show.add(minutes: 1) }
                    Button("+5′") { show.add(minutes: 5) }
                }
                HStack(spacing: 6) {
                    Button(show.isPaused ? L("Resume") : L("Pause")) { show.togglePause() }
                    Button(L("Stop"), role: .destructive) { show.stop() }
                }
                Button {
                    show.toggleStage()
                } label: {
                    Label(show.isOnStage ? L("Hide stage display") : L("Show on stage display"),
                          systemImage: show.isOnStage ? "rectangle.slash" : "rectangle.inset.filled")
                }
                .help(show.hasExternalDisplay ? L("Full screen on the external display. Double-click it to close.")
                                              : L("Full screen on this display. Double-click it to close."))
            }
            .buttonStyle(.glass).controlSize(.small)
        }
        .frame(maxHeight: .infinity)
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: 9) {
            TextField(L("Label, e.g. Doors open, Set 1, Break"), text: $label)
                .textFieldStyle(.roundedBorder).controlSize(.small).frame(maxWidth: 300)
            HStack(spacing: 6) {
                Text(L("Countdown")).font(.system(size: 11)).foregroundStyle(Color.notchSecondary).frame(width: 74, alignment: .leading)
                ForEach([5.0, 10, 15, 20, 30, 45, 60, 90], id: \.self) { minutes in
                    Button(minutes < 60 ? "\(Int(minutes))′" : "\(Int(minutes / 60)) h\(Int(minutes) % 60 == 0 ? "" : " 30")") {
                        show.startCountdown(minutes: minutes, label: label)
                    }
                }
            }
            HStack(spacing: 6) {
                Text(L("Until")).font(.system(size: 11)).foregroundStyle(Color.notchSecondary).frame(width: 74, alignment: .leading)
                DatePicker("", selection: $until, displayedComponents: .hourAndMinute)
                    .labelsHidden().controlSize(.small).frame(width: 80)
                Button(L("Start")) {
                    let parts = Calendar.current.dateComponents([.hour, .minute], from: until)
                    show.startUntil(hour: parts.hour ?? 0, minute: parts.minute ?? 0, label: label)
                }
                Button { show.startCountUp(label: label) } label: {
                    Label(L("Count up"), systemImage: "stopwatch")
                }
            }
            Text(L("Turns yellow 5 minutes and orange 1 minute before the end, red in overtime."))
                .font(.system(size: 10)).foregroundStyle(Color.notchTertiary)
        }
        .buttonStyle(.glass).controlSize(.small)
    }
}
