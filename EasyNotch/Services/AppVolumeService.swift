import AppKit
import CoreAudio
import Combine

/// Volume per app. Apps at 100 % are left alone; for any other level EasyNotch taps the app's
/// audio (muting it on the speakers) and plays it back itself at the chosen level.
final class AppVolumeService: ObservableObject {
    struct AudioApp: Identifiable, Equatable {
        let id: String            // bundle ID of the app the sound belongs to
        let name: String
        let icon: NSImage
        var processes: [AudioObjectID]
        var isPlaying: Bool

        static func == (lhs: AudioApp, rhs: AudioApp) -> Bool {
            lhs.id == rhs.id && lhs.name == rhs.name && lhs.processes == rhs.processes && lhs.isPlaying == rhs.isPlaying
        }
    }

    @Published private(set) var apps: [AudioApp] = []
    @Published private(set) var volumes: [String: Float]
    @Published private(set) var error: String?

    private final class Gain: @unchecked Sendable { var value: Float = 1 }
    private struct ActiveTap { let tap: ProcessTap; let gain: Gain; let processes: [AudioObjectID] }

    private var taps: [String: ActiveTap] = [:]
    private var timer: Timer?
    private var observing = false

    init() {
        volumes = (UserDefaults.standard.dictionary(forKey: "appVolumes") as? [String: Float]) ?? [:]
    }

    /// Starts watching which apps play sound. Taps for saved volumes are created when those apps play.
    func start() {
        guard timer == nil else { return }
        if !observing {
            observing = true
            CoreAudioUtil.observeDefaultOutput { [weak self] in self?.rebuildAll() }
        }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.refresh() }
    }

    /// Stops watching when no app has a custom level (the Audio panel starts it again).
    func stopIfIdle() {
        guard volumes.isEmpty, taps.isEmpty else { return }
        timer?.invalidate()
        timer = nil
    }

    func volume(for app: AudioApp) -> Float { volumes[app.id] ?? 1 }

    func setVolume(_ value: Float, for app: AudioApp) {
        let value = min(1, max(0, value))
        volumes[app.id] = value >= 0.995 ? nil : value
        UserDefaults.standard.set(volumes, forKey: "appVolumes")
        if let active = taps[app.id] {
            active.gain.value = value
            if value >= 0.995 { removeTap(app.id) }
        } else if value < 0.995 {
            createTap(for: app, gain: value)
        }
    }

    func reset() {
        for id in taps.keys { removeTap(id) }
        volumes = [:]
        UserDefaults.standard.removeObject(forKey: "appVolumes")
    }

    // MARK: Apps

    private func refresh() {
        var grouped: [String: AudioApp] = [:]
        let ownPID = ProcessInfo.processInfo.processIdentifier
        for object in CoreAudioUtil.processObjects() {
            guard let pid = CoreAudioUtil.pid(of: object), pid != ownPID,
                  let running = NSRunningApplication(processIdentifier: pid),
                  let owner = Self.owningApp(of: running) else { continue }
            let playing = CoreAudioUtil.isRunningOutput(object)
            if var app = grouped[owner.id] {
                app.processes.append(object)
                app.isPlaying = app.isPlaying || playing
                grouped[owner.id] = app
            } else {
                grouped[owner.id] = AudioApp(id: owner.id, name: owner.name, icon: owner.icon,
                                             processes: [object], isPlaying: playing)
            }
        }
        // Playing apps and apps with a custom level are listed; the rest would be noise
        let list = grouped.values
            .filter { $0.isPlaying || volumes[$0.id] != nil }
            .sorted { ($0.isPlaying ? 0 : 1, $0.name) < ($1.isPlaying ? 0 : 1, $1.name) }
        if list != apps { apps = list }

        for app in list {
            guard let level = volumes[app.id] else { continue }
            if let active = taps[app.id] {
                // A new helper process (e.g. a browser tab) started: rebuild the tap with it
                if Set(active.processes) != Set(app.processes) { removeTap(app.id); createTap(for: app, gain: level) }
            } else if app.isPlaying {
                createTap(for: app, gain: level)
            }
        }
        for id in taps.keys where grouped[id] == nil { removeTap(id) }
    }

    /// Helpers (browser renderers, WebKit audio) count for the app that contains them.
    private static func owningApp(of running: NSRunningApplication) -> (id: String, name: String, icon: NSImage)? {
        var url = running.bundleURL
        if let path = url?.path, let range = path.range(of: ".app/") {
            url = URL(fileURLWithPath: String(path[..<range.lowerBound]) + ".app")
        }
        guard let url, let bundle = Bundle(url: url), let id = bundle.bundleIdentifier else {
            guard let id = running.bundleIdentifier else { return nil }
            return (id, running.localizedName ?? id, running.icon ?? NSImage())
        }
        let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        return (id, name, NSWorkspace.shared.icon(forFile: url.path))
    }

    // MARK: Taps

    private func createTap(for app: AudioApp, gain value: Float) {
        let gain = Gain()
        gain.value = value
        do {
            let tap = try ProcessTap(processes: app.processes, mute: true) { input, output in
                let inputs = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
                let outputs = UnsafeMutableAudioBufferListPointer(output)
                // Silence first; only the first output stream (the speakers) gets the app's audio
                for buffer in outputs {
                    if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) }
                }
                // The tap's stereo mix is the last input stream (the device's own inputs come first)
                guard let source = inputs.last, let inData = source.mData,
                      let target = outputs.first, let outData = target.mData else { return }
                let inChannels = max(1, Int(source.mNumberChannels))
                let outChannels = max(1, Int(target.mNumberChannels))
                let frames = min(Int(source.mDataByteSize) / (4 * inChannels), Int(target.mDataByteSize) / (4 * outChannels))
                let inSamples = inData.assumingMemoryBound(to: Float.self)
                let outSamples = outData.assumingMemoryBound(to: Float.self)
                let level = gain.value
                for frame in 0..<frames {
                    for channel in 0..<outChannels {
                        outSamples[frame * outChannels + channel] =
                            inSamples[frame * inChannels + min(channel, inChannels - 1)] * level
                    }
                }
            }
            taps[app.id] = ActiveTap(tap: tap, gain: gain, processes: app.processes)
            error = nil
        } catch {
            self.error = L("Allow EasyNotch to record system audio in System Settings → Privacy & Security.")
            log.error("App volume tap failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func removeTap(_ id: String) {
        taps[id]?.tap.invalidate()
        taps[id] = nil
    }

    private func rebuildAll() {
        let ids = Array(taps.keys)
        for id in ids { removeTap(id) }
        refresh()
    }
}
