import SwiftUI
import AVFoundation

/// Timer, keep awake, system stats, audio output, text capture, dictation and mirror.
struct ToolsView: View {
    enum Section: String, CaseIterable, Identifiable {
        case timer, show, focus, notes, calculator, toggles, system, audio, capture, record, mirror
        var id: String { rawValue }
        var symbol: String {
            switch self {
            case .timer: return "timer"
            case .show: return "theatermasks.fill"
            case .focus: return "brain.head.profile"
            case .notes: return "note.text"
            case .calculator: return "plus.forwardslash.minus"
            case .toggles: return "switch.2"
            case .record: return "record.circle"
            case .system: return "cpu"
            case .audio: return "hifispeaker.2.fill"
            case .capture: return "text.viewfinder"
            case .mirror: return "person.crop.square"
            }
        }
        var title: String {
            switch self {
            case .timer: return L("Timer")
            case .show: return L("Show timer")
            case .focus: return L("Focus")
            case .notes: return L("Notes & To-dos")
            case .calculator: return L("Calculator")
            case .toggles: return L("Quick Toggles")
            case .record: return L("Record")
            case .system: return L("System")
            case .audio: return L("Audio")
            case .capture: return L("Text & color")
            case .mirror: return L("Mirror")
            }
        }
    }

    @AppStorage("toolsSection") private var section: Section = .timer
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 2) {
                ForEach(Section.allCases) { item in
                    Button { section = item } label: {
                        HStack(spacing: 8) {
                            Image(systemName: item.symbol).frame(width: 18)
                            Text(item.title).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 10).padding(.vertical, 4.5)
                        .background(RoundedRectangle(cornerRadius: 9)
                            .fill(Color.white.opacity(section == item ? 0.14 : 0)))
                        .foregroundStyle(section == item ? Color.white : Color.white.opacity(0.65))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            }
            .frame(width: 150)

            Group {
                switch section {
                case .timer: TimerPanel()
                case .show: ShowTimerPanel()
                case .focus: FocusPanel()
                case .notes: NotesSection()
                case .calculator: CalculatorPanel()
                case .toggles: TogglesPanel()
                case .record: RecordPanel()
                case .system: SystemPanel()
                case .audio: AudioPanel()
                case .capture: CapturePanel()
                case .mirror: MirrorPanel()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(12)
            .notchCard(settings.panelStyle)
        }
    }
}

// MARK: - Timer & keep awake

private struct TimerPanel: View {
    @EnvironmentObject var timer: TimerService
    @EnvironmentObject var keepAwake: KeepAwakeService

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text(L("Timer")).font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.notchSecondary)
                if timer.isActive {
                    TimelineView(.periodic(from: .now, by: 0.5)) { context in
                        Text(timer.display(at: context.date))
                            .font(.system(size: 34, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.orange)
                    }
                    HStack(spacing: 8) {
                        Button(timer.isPaused ? L("Resume") : L("Pause")) { timer.togglePause() }
                        Button(L("Stop"), role: .destructive) { timer.stop() }
                    }
                    .buttonStyle(.glass).controlSize(.small)
                } else {
                    HStack(spacing: 6) {
                        ForEach([1.0, 5, 10, 25, 45], id: \.self) { minutes in
                            Button("\(Int(minutes))′") { timer.startTimer(minutes: minutes) }
                                .buttonStyle(.glass).controlSize(.small)
                        }
                    }
                    Button { timer.startStopwatch() } label: {
                        Label(L("Stopwatch"), systemImage: "stopwatch")
                    }
                    .buttonStyle(.glass).controlSize(.small)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 8) {
                Text(L("Keep awake")).font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.notchSecondary)
                if keepAwake.isActive {
                    Label(keepAwake.until.map { LF("Until %@", $0.formatted(date: .omitted, time: .shortened)) } ?? L("Until turned off"),
                          systemImage: "cup.and.saucer.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.yellow)
                    Button(L("Turn off")) { keepAwake.deactivate() }
                        .buttonStyle(.glass).controlSize(.small)
                } else {
                    HStack(spacing: 6) {
                        Button("30′") { keepAwake.activate(minutes: 30) }
                        Button("1 h") { keepAwake.activate(minutes: 60) }
                        Button("2 h") { keepAwake.activate(minutes: 120) }
                        Button("∞") { keepAwake.activate(minutes: nil) }
                    }
                    .buttonStyle(.glass).controlSize(.small)
                }
                Toggle(L("Keep display on"), isOn: $keepAwake.keepDisplayOn)
                    .toggleStyle(.switch).controlSize(.mini)
                    .font(.system(size: 11))
            }
            .frame(width: 190, alignment: .leading)
        }
    }
}

// MARK: - System stats

private struct SystemPanel: View {
    @EnvironmentObject var stats: SystemStatsService
    @EnvironmentObject var power: PowerService

    var body: some View {
        let s = stats.stats
        VStack(alignment: .leading, spacing: 10) {
            stat(L("CPU"), "cpu", s.cpu, "\(Int((s.cpu * 100).rounded())) %")
            stat(L("Memory"), "memorychip", s.memoryTotal > 0 ? s.memoryUsed / s.memoryTotal : 0,
                 "\(SystemStatsService.bytes(s.memoryUsed)) / \(SystemStatsService.bytes(s.memoryTotal))")
            stat(L("Disk"), "internaldrive", s.diskTotal > 0 ? 1 - s.diskFree / s.diskTotal : 0,
                 LF("%@ free", SystemStatsService.bytes(s.diskFree)))
            HStack(spacing: 14) {
                Label(SystemStatsService.rate(s.download), systemImage: "arrow.down")
                Label(SystemStatsService.rate(s.upload), systemImage: "arrow.up")
                Spacer()
                if power.hasBattery {
                    Label([("\(power.level) %"), power.remainingText].compactMap { $0 }.joined(separator: " · "),
                          systemImage: power.isCharging ? "battery.100percent.bolt" : "battery.75percent")
                }
            }
            .font(.system(size: 11).monospacedDigit())
            .foregroundStyle(Color.notchSecondary)
        }
        .onAppear { stats.start() }
        .onDisappear { stats.stop() }
    }

    private func stat(_ title: String, _ symbol: String, _ value: Double, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Label(title, systemImage: symbol).font(.system(size: 11, weight: .semibold))
                Spacer()
                Text(text).font(.system(size: 11).monospacedDigit()).foregroundStyle(Color.notchSecondary)
            }
            LevelBar(value: value, tint: value > 0.85 ? .red : value > 0.6 ? .orange : .green)
        }
    }
}

// MARK: - Audio output

private struct AudioPanel: View {
    @State private var devices: [AudioDevices.Device] = []
    @State private var current = Volume.defaultOutputDevice
    @State private var volume = Double(Volume.level)

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            outputs.frame(maxWidth: .infinity)
            AppVolumeList().frame(width: 190)
        }
    }

    private var outputs: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "speaker.fill").foregroundStyle(Color.notchSecondary)
                Slider(value: $volume, in: 0...1) { _ in }
                    .onChange(of: volume) { Volume.level = Float(volume); Volume.isMuted = volume < 0.01 }
                Image(systemName: "speaker.wave.3.fill").foregroundStyle(Color.notchSecondary)
            }
            .font(.system(size: 11))

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 3) {
                    ForEach(devices) { device in
                        Button {
                            AudioDevices.setDefaultOutput(device.id)
                            current = device.id
                            volume = Double(Volume.level)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: device.symbol).frame(width: 20)
                                Text(device.name).lineLimit(1)
                                Spacer()
                                if device.id == current { Image(systemName: "checkmark").foregroundStyle(.blue) }
                            }
                            .font(.system(size: 12))
                            .padding(.horizontal, 8).padding(.vertical, 5)
                            .background(RoundedRectangle(cornerRadius: 8)
                                .fill(Color.white.opacity(device.id == current ? 0.12 : 0.0001)))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .onAppear {
            devices = AudioDevices.outputs()
            current = Volume.defaultOutputDevice
            volume = Double(Volume.level)
        }
    }
}

// MARK: - Text capture & dictation

private struct CapturePanel: View {
    @EnvironmentObject var dictation: DictationService
    @EnvironmentObject var viewModel: NotchViewModel
    @State private var captured: String?

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text(L("Copy text from screen")).font(.system(size: 12, weight: .semibold))
                Text(L("Select an area, the text in it is copied."))
                    .font(.system(size: 11)).foregroundStyle(Color.notchSecondary)
                Button {
                    viewModel.isPinned = false
                    viewModel.setExpanded(false)
                    TextRecognizer.captureAndRecognize { text in
                        captured = text
                        if let text {
                            viewModel.show(.hint(symbol: "text.viewfinder", text: LF("%d characters copied", text.count), tint: .green), for: 2.5)
                        }
                    }
                } label: {
                    Label(L("Select area"), systemImage: "viewfinder")
                }
                .buttonStyle(.glass).controlSize(.small)
                if let captured {
                    Text(captured).font(.system(size: 10)).foregroundStyle(Color.notchTertiary).lineLimit(2)
                }
                Divider().opacity(0.3)
                ColorPickerRow()
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(L("Dictation")).font(.system(size: 12, weight: .semibold))
                    Spacer()
                    if !dictation.text.isEmpty && !dictation.isRecording {
                        Button(L("Copy")) { dictation.copy() }.controlSize(.mini)
                    }
                }
                ScrollView {
                    Text(dictation.text.isEmpty ? L("Press the microphone and speak.") : dictation.text)
                        .font(.system(size: 12))
                        .foregroundStyle(dictation.text.isEmpty ? Color.notchTertiary : .white)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .frame(height: 70)
                HStack {
                    Button { dictation.toggle() } label: {
                        Image(systemName: dictation.isRecording ? "stop.fill" : "mic.fill")
                            .foregroundStyle(dictation.isRecording ? .red : .white)
                            .frame(width: 22, height: 22)
                    }
                    .buttonStyle(.glass).buttonBorderShape(.circle)
                    if let error = dictation.error {
                        Text(error).font(.system(size: 10)).foregroundStyle(.orange).lineLimit(2)
                    }
                }
            }
            .frame(width: 220)
        }
    }
}

// MARK: - Mirror

private struct MirrorPanel: View {
    @State private var authorized = AVCaptureDevice.authorizationStatus(for: .video) == .authorized
    @EnvironmentObject var deviceActivity: DeviceActivityProxy

    var body: some View {
        Group {
            if authorized {
                CameraPreview()
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .onAppear { deviceActivity.service?.ownCameraUse = true }
                    .onDisappear { deviceActivity.service?.ownCameraUse = false }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "camera.fill").font(.system(size: 24)).foregroundStyle(Color.notchSecondary)
                    Button(L("Allow Camera")) {
                        AVCaptureDevice.requestAccess(for: .video) { granted in
                            DispatchQueue.main.async { authorized = granted }
                        }
                    }
                    .controlSize(.small)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

/// Lets views reach the device activity service (it isn't an ObservableObject).
final class DeviceActivityProxy: ObservableObject {
    weak var service: DeviceActivityService?
}

/// Live, mirrored front camera.
struct CameraPreview: NSViewRepresentable {
    final class PreviewView: NSView {
        let session = AVCaptureSession()
        private let previewLayer: AVCaptureVideoPreviewLayer

        override init(frame: NSRect) {
            previewLayer = AVCaptureVideoPreviewLayer(session: session)
            super.init(frame: frame)
            wantsLayer = true
            previewLayer.videoGravity = .resizeAspectFill
            previewLayer.connection?.automaticallyAdjustsVideoMirroring = false
            previewLayer.connection?.isVideoMirrored = true
            layer?.addSublayer(previewLayer)

            if let device = AVCaptureDevice.default(for: .video),
               let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) {
                session.addInput(input)
            }
            DispatchQueue.global(qos: .userInitiated).async { [session] in session.startRunning() }
        }

        required init?(coder: NSCoder) { fatalError() }

        override func layout() {
            super.layout()
            previewLayer.frame = bounds
        }

        deinit {
            let session = self.session
            DispatchQueue.global().async { session.stopRunning() }
        }
    }

    func makeNSView(context: Context) -> PreviewView { PreviewView(frame: .zero) }
    func updateNSView(_ view: PreviewView, context: Context) {}
}
