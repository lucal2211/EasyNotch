import AppKit
@preconcurrency import AVFoundation
import CoreAudio
import Speech
import Combine

/// Live captions and lecture recording. Audio comes from the microphone or from what the Mac
/// plays (a system audio tap) and is transcribed on this Mac with SpeechAnalyzer.
/// Lecture mode also saves the audio (.m4a) and the transcript (.txt).
final class TranscriptionService: ObservableObject, @unchecked Sendable {
    enum Source: String, CaseIterable, Identifiable {
        case microphone, system
        var id: String { rawValue }
        var title: String { self == .microphone ? L("Microphone") : L("Mac audio") }
        var symbol: String { self == .microphone ? "mic.fill" : "speaker.wave.2.fill" }
    }

    enum Mode { case captions, lecture }

    struct Recording: Identifiable, Equatable {
        var id: URL { audio }
        let audio: URL
        var transcript: URL? { Self.sibling(audio, "txt") }
        var summary: URL? { Self.sibling(audio, "md") }
        var date: Date

        private static func sibling(_ url: URL, _ ext: String) -> URL? {
            let file = url.deletingPathExtension().appendingPathExtension(ext)
            return FileManager.default.fileExists(atPath: file.path) ? file : nil
        }
    }

    @Published private(set) var mode: Mode?
    @Published private(set) var source: Source = .microphone
    @Published private(set) var isPreparing = false
    @Published private(set) var caption = ""
    @Published private(set) var error: String?
    @Published private(set) var startDate: Date?
    @Published private(set) var recordings: [Recording] = []
    @Published private(set) var summarizing: Set<URL> = []

    var isRunning: Bool { mode != nil }

    private var analyzer: SpeechAnalyzer?
    private var transcriber: SpeechTranscriber?
    private var inputBuilder: AsyncStream<AnalyzerInput>.Continuation?
    private var resultsTask: Task<Void, Never>?
    private var analyzerFormat: AVAudioFormat?

    private let engine = AVAudioEngine()
    private var tap: ProcessTap?
    private let processing = DispatchQueue(label: "de.luca.easynotch.transcription")
    private var toAnalyzer: AVAudioConverter?
    private var toFile: AVAudioConverter?
    private var audioFile: AVAudioFile?
    private var audioURL: URL?

    private var finals: [(offset: TimeInterval, text: String)] = []
    private var volatile = ""

    static var folder: URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let folder = documents.appendingPathComponent("EasyNotch Recordings", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    init() {
        loadRecordings()
    }

    // MARK: Start / stop

    func start(_ mode: Mode, source: Source) {
        guard !isRunning, !isPreparing else { return }
        error = nil
        self.source = source
        isPreparing = true
        Task { @MainActor in
            do {
                if source == .microphone, AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
                    _ = await AVCaptureDevice.requestAccess(for: .audio)
                }
                try await prepare()
                try begin(mode)
            } catch {
                self.error = error.localizedDescription
                self.teardown()
            }
            self.isPreparing = false
        }
    }

    func stop() {
        guard isRunning else { return }
        let wasLecture = mode == .lecture
        let url = audioURL
        // Only touch the input node for the microphone: creating it asks for microphone access
        if source == .microphone {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        tap?.invalidate()
        tap = nil
        let analyzer = analyzer
        inputBuilder?.finish()
        Task { @MainActor in
            try? await analyzer?.finalizeAndFinishThroughEndOfInput()
            try? await Task.sleep(for: .milliseconds(300))
            if wasLecture, let url { self.saveTranscript(for: url) }
            self.teardown()
            self.loadRecordings()
        }
        mode = nil
    }

    @MainActor
    private func prepare() async throws {
        let wanted = AppSettings.shared.transcriptionLanguage.isEmpty
            ? Locale.current : Locale(identifier: AppSettings.shared.transcriptionLanguage)
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: wanted) else {
            throw NSError(domain: "EasyNotch", code: 1, userInfo: [NSLocalizedDescriptionKey:
                LF("Transcription isn't available for %@.", wanted.identifier)])
        }
        let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [],
                                            reportingOptions: [.volatileResults], attributeOptions: [])
        // The language model is downloaded once
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await request.downloadAndInstall()
        }
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        analyzerFormat = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber])
        let (stream, builder) = AsyncStream<AnalyzerInput>.makeStream()
        try await analyzer.start(inputSequence: stream)
        self.analyzer = analyzer
        self.transcriber = transcriber
        inputBuilder = builder

        resultsTask = Task { [weak self] in
            do {
                for try await result in transcriber.results {
                    let text = String(result.text.characters)
                    await MainActor.run { self?.received(text, isFinal: result.isFinal) }
                }
            } catch {
                await MainActor.run { self?.error = error.localizedDescription }
            }
        }
    }

    @MainActor
    private func begin(_ mode: Mode) throws {
        finals = []
        volatile = ""
        caption = ""
        audioURL = nil
        audioFile = nil

        if mode == .lecture {
            audioURL = Self.folder.appendingPathComponent(LF("Lecture %@", ScreenRecorder.fileStamp()))
                .appendingPathExtension("m4a")
        }

        switch source {
        case .microphone:
            guard AVCaptureDevice.authorizationStatus(for: .audio) != .denied else {
                throw NSError(domain: "EasyNotch", code: 2, userInfo: [NSLocalizedDescriptionKey:
                    L("Allow the microphone in System Settings → Privacy & Security.")])
            }
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            try configure(sourceFormat: format)
            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 4096, format: format) { [weak self] buffer, _ in
                self?.processing.async { self?.process(buffer) }
            }
            engine.prepare()
            try engine.start()

        case .system:
            let own = CoreAudioUtil.ownProcessObject().map { [$0] } ?? []
            var tapFormat: AVAudioFormat?
            let tap = try ProcessTap(processes: nil, excluding: own, mute: false) { [weak self] input, output in
                // Leave the speakers alone: the tapped audio still plays normally
                for buffer in UnsafeMutableAudioBufferListPointer(output) {
                    if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) }
                }
                guard let self, let format = tapFormat, let copy = Self.copy(input, format: format) else { return }
                self.processing.async { self.process(copy) }
            }
            guard let format = tap.format else {
                tap.invalidate()
                throw NSError(domain: "EasyNotch", code: 3, userInfo: [NSLocalizedDescriptionKey:
                    L("Allow EasyNotch to record system audio in System Settings → Privacy & Security.")])
            }
            try configure(sourceFormat: format)
            tapFormat = format
            self.tap = tap
        }

        startDate = Date()
        self.mode = mode
    }

    /// Sets up the converters for the analyzer and, in lecture mode, the audio file.
    private func configure(sourceFormat: AVAudioFormat) throws {
        if let analyzerFormat {
            toAnalyzer = AVAudioConverter(from: sourceFormat, to: analyzerFormat)
        }
        guard let audioURL else { return }
        let mono = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sourceFormat.sampleRate,
                                 channels: 1, interleaved: false)!
        toFile = AVAudioConverter(from: sourceFormat, to: mono)
        audioFile = try AVAudioFile(forWriting: audioURL, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: sourceFormat.sampleRate,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 64_000,
        ], commonFormat: .pcmFormatFloat32, interleaved: false)
    }

    /// Copies the tap's buffer list (only valid inside the IO block) into a PCM buffer.
    private static func copy(_ list: UnsafePointer<AudioBufferList>, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: list))
        let target = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1)?.mutableAudioBufferList
        let needed = target.map { Int(UnsafeMutableAudioBufferListPointer($0).count) } ?? 1
        // The aggregate device lists the output device's own inputs (e.g. an AirPods microphone)
        // first; the tap's streams are the last ones.
        guard buffers.count >= needed, format.streamDescription.pointee.mBytesPerFrame > 0 else { return nil }
        let sources = Array(buffers.suffix(needed))
        let frames = sources[0].mDataByteSize / format.streamDescription.pointee.mBytesPerFrame
        guard frames > 0, let copy = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return nil }
        copy.frameLength = frames
        let targets = UnsafeMutableAudioBufferListPointer(copy.mutableAudioBufferList)
        for (index, source) in sources.enumerated() where index < targets.count {
            guard let from = source.mData, let to = targets[index].mData else { continue }
            memcpy(to, from, Int(min(source.mDataByteSize, targets[index].mDataByteSize)))
        }
        return copy
    }

    /// Runs on the processing queue.
    private func process(_ buffer: AVAudioPCMBuffer) {
        if let converter = toAnalyzer, let converted = Self.convert(buffer, with: converter) {
            inputBuilder?.yield(AnalyzerInput(buffer: converted))
        }
        if let converter = toFile, let file = audioFile, let mono = Self.convert(buffer, with: converter) {
            try? file.write(from: mono)
        }
    }

    private static func convert(_ buffer: AVAudioPCMBuffer, with converter: AVAudioConverter) -> AVAudioPCMBuffer? {
        let ratio = converter.outputFormat.sampleRate / converter.inputFormat.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio + 32)
        guard let output = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: capacity) else { return nil }
        var consumed = false
        var error: NSError?
        converter.convert(to: output, error: &error) { _, status in
            if consumed {
                status.pointee = .noDataNow
                return nil
            }
            consumed = true
            status.pointee = .haveData
            return buffer
        }
        return error == nil && output.frameLength > 0 ? output : nil
    }

    @MainActor
    private func teardown() {
        resultsTask?.cancel()
        resultsTask = nil
        analyzer = nil
        transcriber = nil
        inputBuilder = nil
        toAnalyzer = nil
        toFile = nil
        audioFile = nil
        audioURL = nil
        startDate = nil
        mode = nil
    }

    // MARK: Results

    @MainActor
    private func received(_ text: String, isFinal: Bool) {
        if isFinal {
            let offset = startDate.map { Date().timeIntervalSince($0) } ?? 0
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { finals.append((offset, trimmed)) }
            volatile = ""
        } else {
            volatile = text
        }
        let recent = (finals.suffix(3).map(\.text) + [volatile]).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        caption = recent.count > 160 ? "…" + String(recent.suffix(160)) : recent
    }

    var fullTranscript: String {
        finals.map { "[\(TimerService.format($0.offset))] \($0.text)" }.joined(separator: "\n")
    }

    func copyTranscript() {
        let text = finals.map(\.text).joined(separator: " ")
        guard !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func elapsed(at date: Date = Date()) -> String {
        guard let startDate else { return "0:00" }
        return TimerService.format(date.timeIntervalSince(startDate))
    }

    // MARK: Recordings

    @MainActor
    private func saveTranscript(for audio: URL) {
        let url = audio.deletingPathExtension().appendingPathExtension("txt")
        try? fullTranscript.write(to: url, atomically: true, encoding: .utf8)
    }

    func loadRecordings() {
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: [.creationDateKey])) ?? []
        recordings = files.filter { $0.pathExtension == "m4a" }
            .map { url in
                let date = (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
                return Recording(audio: url, date: date)
            }
            .sorted { $0.date > $1.date }
    }

    /// Copies the transcript with a short request to the clipboard and opens the Claude app
    /// (or claude.ai), so it can be summarized with a Claude subscription instead of the API.
    @discardableResult
    func openInClaude(_ recording: Recording) -> Bool {
        guard let transcript = recording.transcript,
              let text = try? String(contentsOf: transcript, encoding: .utf8), !text.isEmpty else {
            error = L("This recording has no transcript.")
            return false
        }
        let prompt = L("Summarize this lecture transcript: a short overview, the key points, definitions and formulas, and open questions. Refer to timestamps where helpful.")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(prompt + "\n\n" + text, forType: .string)
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.anthropic.claudefordesktop") {
            NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
        } else if let url = URL(string: "https://claude.ai/new") {
            NSWorkspace.shared.open(url)
        }
        return true
    }

    /// Summarizes a lecture transcript with Claude and saves it as Markdown next to the recording.
    func summarize(_ recording: Recording) {
        guard let transcript = recording.transcript,
              let text = try? String(contentsOf: transcript, encoding: .utf8), !text.isEmpty else {
            error = L("This recording has no transcript.")
            return
        }
        guard let key = Keychain.read(ChatService.keychainAccount), !key.isEmpty else {
            error = L("Add your Anthropic API key in Settings → AI.")
            return
        }
        summarizing.insert(recording.audio)
        Task { @MainActor in
            do {
                let summary = try await AIRequest.complete(
                    system: "You summarize lecture transcripts for a university student. Write in the language of the transcript. Use Markdown: a short overview, the key points as a list, definitions and formulas (LaTeX) if any, open questions. Reference timestamps like [12:34] where helpful.",
                    prompt: text, key: key, maxTokens: 4000)
                let url = recording.audio.deletingPathExtension().appendingPathExtension("md")
                try summary.write(to: url, atomically: true, encoding: .utf8)
                NSWorkspace.shared.open(url)
            } catch {
                self.error = error.localizedDescription
            }
            self.summarizing.remove(recording.audio)
            self.loadRecordings()
        }
    }
}

/// A single, non-streaming request to the Anthropic Messages API.
enum AIRequest {
    static func complete(system: String, prompt: String, key: String, maxTokens: Int) async throws -> String {
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 180
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        let body: [String: Any] = [
            "model": AppSettings.shared.chatModel,
            "max_tokens": maxTokens,
            "system": system,
            "messages": [["role": "user", "content": prompt]],
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: request)
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            let message = (json?["error"] as? [String: Any])?["message"] as? String
            throw NSError(domain: "EasyNotch", code: http.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: message ?? "HTTP \(http.statusCode)"])
        }
        let blocks = json?["content"] as? [[String: Any]] ?? []
        return blocks.compactMap { $0["text"] as? String }.joined()
    }
}
