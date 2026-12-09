import AppKit
import Combine

/// System-wide Now Playing via the bundled mediaremote-adapter.
/// Since macOS 15.4 MediaRemote only answers Apple processes, so the adapter
/// runs inside /usr/bin/perl and streams JSON lines to us.
final class NowPlayingService: ObservableObject {
    struct Track: Equatable {
        var title: String
        var artist: String
        var album: String
        var artwork: NSImage?
        var accent: NSColor?
        var bundleID: String?
        var duration: Double?
        var elapsed: Double?
        var timestamp: Date?
        var rate: Double
        var isPlaying: Bool
        /// MediaRemote modes: shuffle 1 off, 2 albums, 3 tracks; repeat 1 off, 2 one, 3 all
        var shuffleMode: Int?
        var repeatMode: Int?

        var isShuffling: Bool { (shuffleMode ?? 1) > 1 }

        /// Estimated playback position right now.
        func position(at date: Date = Date()) -> Double {
            guard let elapsed else { return 0 }
            guard isPlaying, let timestamp else { return elapsed }
            let value = elapsed + date.timeIntervalSince(timestamp) * max(rate, 1)
            if let duration { return min(value, duration) }
            return value
        }
    }

    // MediaRemote command IDs
    enum Command: Int {
        case play = 0, pause = 1, togglePlayPause = 2, nextTrack = 4, previousTrack = 5
    }

    @Published private(set) var track: Track?
    @Published private(set) var isAvailable = true
    @Published private(set) var lastPlayed: Date?

    private var process: Process?
    private var buffer = Data()
    private var state: [String: Any] = [:]
    private var lastArtworkString: String?
    private var restarts = 0
    private let queue = DispatchQueue(label: "easynotch.nowplaying")

    private var scriptURL: URL? { Bundle.main.url(forResource: "mediaremote-adapter", withExtension: "pl") }
    private var frameworkURL: URL? { Bundle.main.url(forResource: "MediaRemoteAdapter", withExtension: "framework") }

    /// Show artwork and equalizer in the collapsed notch while playing and for 10 s after pausing.
    var showsInCollapsedNotch: Bool {
        guard AppSettings.shared.nowPlayingEnabled, let track else { return false }
        if track.isPlaying { return true }
        if let lastPlayed { return Date().timeIntervalSince(lastPlayed) < 10 }
        return false
    }

    // MARK: Process

    func start() {
        guard process == nil else { return }
        guard let script = scriptURL, let framework = frameworkURL else {
            isAvailable = false
            return
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = [script.path, framework.path, "stream", "--micros", "--debounce=60"]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            DispatchQueue.main.async { self?.consume(data) }
        }
        process.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async { self?.handleTermination() }
        }

        do {
            try process.run()
            self.process = process
        } catch {
            NSLog("EasyNotch: failed to start media adapter: \(error)")
            isAvailable = false
        }
    }

    func stop() {
        process?.terminationHandler = nil
        process?.terminate()
        process = nil
        buffer.removeAll()
        state.removeAll()
        track = nil
    }

    private func handleTermination() {
        process = nil
        guard AppSettings.shared.nowPlayingEnabled else { return }
        if restarts < 5 {
            restarts += 1
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.start() }
        } else {
            isAvailable = false
            NSLog("EasyNotch: media adapter keeps failing, giving up")
        }
    }

    // MARK: Parsing

    private func consume(_ data: Data) {
        buffer.append(data)
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<newline]
            buffer.removeSubrange(buffer.startIndex...newline)
            parse(Data(line))
        }
    }

    private func parse(_ line: Data) {
        guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              object["type"] as? String == "data",
              let payload = object["payload"] as? [String: Any] else { return }

        restarts = 0
        isAvailable = true

        if object["diff"] as? Bool == true {
            for (key, value) in payload {
                if value is NSNull { state.removeValue(forKey: key) } else { state[key] = value }
            }
        } else {
            state = payload
        }
        updateTrack()
    }

    private func updateTrack() {
        guard let title = state["title"] as? String, !title.isEmpty else {
            track = nil
            return
        }

        var artwork = track?.artwork
        var accent = track?.accent
        let artworkString = state["artworkData"] as? String
        if artworkString != lastArtworkString {
            lastArtworkString = artworkString
            artwork = artworkString.flatMap { Data(base64Encoded: $0) }.flatMap { NSImage(data: $0) }
            accent = artwork?.averageColor
        }

        func seconds(_ key: String) -> Double? {
            (state[key] as? NSNumber).map { $0.doubleValue / 1_000_000 }
        }

        let isPlaying = state["playing"] as? Bool ?? false

        // Apple Music reports shuffle/repeat only inside its supported commands
        var shuffle = (state["shuffleMode"] as? NSNumber)?.intValue
        var repeatMode = (state["repeatMode"] as? NSNumber)?.intValue
        if let commands = state["supportedCommands"] as? [[String: Any]] {
            for command in commands {
                guard let options = command["options"] as? [String: Any] else { continue }
                if shuffle == nil, let value = options["kMRMediaRemoteCommandInfoShuffleMode"] as? NSNumber {
                    shuffle = value.intValue
                }
                if repeatMode == nil, let value = options["kMRMediaRemoteCommandInfoRepeatMode"] as? NSNumber {
                    repeatMode = value.intValue
                }
            }
        }
        let newTrack = Track(
            title: title,
            artist: state["artist"] as? String ?? "",
            album: state["album"] as? String ?? "",
            artwork: artwork,
            accent: accent,
            bundleID: state["parentApplicationBundleIdentifier"] as? String ?? state["bundleIdentifier"] as? String,
            duration: seconds("durationMicros"),
            elapsed: seconds("elapsedTimeMicros"),
            timestamp: seconds("timestampEpochMicros").map { Date(timeIntervalSince1970: $0) },
            rate: (state["playbackRate"] as? NSNumber)?.doubleValue ?? 1,
            isPlaying: isPlaying,
            shuffleMode: shuffle,
            repeatMode: repeatMode)

        if track?.isPlaying == true && !isPlaying {
            lastPlayed = Date()
            // Collapse the wings once the pause grace period is over
            DispatchQueue.main.asyncAfter(deadline: .now() + 10.5) { [weak self] in self?.objectWillChange.send() }
        }
        if isPlaying { lastPlayed = Date() }
        track = newTrack
    }

    // MARK: Controls

    func send(_ command: Command) {
        // Show the new state right away; the stream confirms it a moment later
        if command == .togglePlayPause, var current = track {
            current.elapsed = current.position()
            current.timestamp = Date()
            current.isPlaying.toggle()
            track = current
        }
        runAdapter(["send", String(command.rawValue)])
    }

    func toggleShuffle() {
        guard var current = track else { return }
        let next = current.isShuffling ? 1 : 3
        current.shuffleMode = next
        track = current
        runAdapter(["shuffle", String(next)])
    }

    /// Off → all → one → off, like the Music app.
    func cycleRepeat() {
        guard var current = track else { return }
        let next: Int
        switch current.repeatMode ?? 1 {
        case 3: next = 2
        case 2: next = 1
        default: next = 3
        }
        current.repeatMode = next
        track = current
        runAdapter(["repeat", String(next)])
    }

    func seek(to seconds: Double) {
        runAdapter(["seek", String(Int(max(0, seconds) * 1_000_000))])
    }

    private func runAdapter(_ arguments: [String]) {
        guard let script = scriptURL, let framework = frameworkURL else { return }
        queue.async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
            process.arguments = [script.path, framework.path] + arguments
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try? process.run()
            process.waitUntilExit()
        }
    }

    func openPlayer() {
        guard let id = track?.bundleID,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
}
