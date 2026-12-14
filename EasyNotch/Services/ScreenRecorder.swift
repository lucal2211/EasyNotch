import AppKit
import ScreenCaptureKit
import AVFoundation
import Combine

/// Records the screen the notch is on to a movie file (ScreenCaptureKit), with system audio
/// and optionally the microphone. The notch itself is left out of the recording.
final class ScreenRecorder: NSObject, ObservableObject, SCStreamDelegate, SCRecordingOutputDelegate {
    @Published private(set) var isRecording = false
    @Published private(set) var startDate: Date?
    @Published private(set) var error: String?
    @Published private(set) var lastRecording: URL?

    /// Called with the finished file.
    var onFinished: ((URL) -> Void)?

    private var stream: SCStream?
    private var output: SCRecordingOutput?
    private var fileURL: URL?

    static var folder: URL {
        let movies = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask)[0]
        let folder = movies.appendingPathComponent("EasyNotch", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    func toggle(microphone: Bool) {
        isRecording ? stop() : start(microphone: microphone)
    }

    func start(microphone: Bool) {
        guard !isRecording else { return }
        error = nil
        Task { @MainActor in
            do {
                try await begin(microphone: microphone)
            } catch {
                self.error = CGPreflightScreenCaptureAccess()
                    ? error.localizedDescription
                    : L("Allow EasyNotch to record the screen in System Settings → Privacy & Security.")
                if !CGPreflightScreenCaptureAccess() { CGRequestScreenCaptureAccess() }
                self.cleanUp()
            }
        }
    }

    @MainActor
    private func begin(microphone: Bool) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let screen = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens[0]
        let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        guard let display = content.displays.first(where: { $0.displayID == displayID }) ?? content.displays.first else {
            throw NSError(domain: "EasyNotch", code: 1, userInfo: [NSLocalizedDescriptionKey: L("No display found.")])
        }
        let own = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        let filter = SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])

        let scale = screen.backingScaleFactor
        let config = SCStreamConfiguration()
        config.width = Int(CGFloat(display.width) * scale)
        config.height = Int(CGFloat(display.height) * scale)
        config.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        config.showsCursor = true
        config.capturesAudio = true
        config.excludesCurrentProcessAudio = true
        config.captureMicrophone = microphone
        config.queueDepth = 6

        let url = Self.folder.appendingPathComponent(LF("Screen Recording %@", Self.fileStamp())).appendingPathExtension("mov")

        let recordingConfig = SCRecordingOutputConfiguration()
        recordingConfig.outputURL = url
        recordingConfig.outputFileType = .mov
        recordingConfig.videoCodecType = .hevc
        let output = SCRecordingOutput(configuration: recordingConfig, delegate: self)

        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addRecordingOutput(output)
        try await stream.startCapture()

        self.stream = stream
        self.output = output
        self.fileURL = url
        startDate = Date()
        isRecording = true
    }

    func stop() {
        guard let stream else { return }
        Task { @MainActor in
            try? await stream.stopCapture()
            self.finish()
        }
    }

    @MainActor
    private func finish() {
        guard isRecording else { return }
        let url = fileURL
        cleanUp()
        if let url {
            lastRecording = url
            // The file is finalized shortly after the stream stops
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.onFinished?(url) }
        }
    }

    @MainActor
    private func cleanUp() {
        stream = nil
        output = nil
        fileURL = nil
        startDate = nil
        isRecording = false
    }

    static func fileStamp(_ date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return formatter.string(from: date)
    }

    func elapsed(at date: Date = Date()) -> String {
        guard let startDate else { return "0:00" }
        return TimerService.format(date.timeIntervalSince(startDate))
    }

    // MARK: Delegates

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        Task { @MainActor in
            self.error = error.localizedDescription
            self.finish()
        }
    }

    func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: Error) {
        Task { @MainActor in
            self.error = error.localizedDescription
        }
    }
}
