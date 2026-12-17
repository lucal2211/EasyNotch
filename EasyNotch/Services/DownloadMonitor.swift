import AppKit
import Combine

/// Watches downloads into ~/Downloads. Safari, Chrome and most other browsers publish the
/// progress of a download for its file (the same progress Finder shows on the icon).
final class DownloadMonitor: ObservableObject, @unchecked Sendable {
    struct Download: Identifiable, Equatable {
        let id: ObjectIdentifier
        var name: String
        var fraction: Double?
    }

    @Published private(set) var downloads: [Download] = []

    /// Called when a download finished (not when it was cancelled).
    var onFinished: ((URL) -> Void)?

    private var subscriber: Any?
    private var observations: [ObjectIdentifier: NSKeyValueObservation] = [:]
    private var progresses: [ObjectIdentifier: Progress] = [:]

    static var folder: URL {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
    }

    func start() {
        guard subscriber == nil else { return }
        subscriber = Progress.addSubscriber(forFileURL: Self.folder) { [weak self] progress in
            DispatchQueue.main.async { self?.add(progress) }
            return { [weak self] in
                DispatchQueue.main.async { self?.remove(progress) }
            }
        }
    }

    func stop() {
        if let subscriber { Progress.removeSubscriber(subscriber) }
        subscriber = nil
        observations.removeAll()
        progresses.removeAll()
        downloads.removeAll()
    }

    /// The download to show in the closed notch: the one that is furthest along.
    var current: Download? {
        downloads.max { ($0.fraction ?? 0) < ($1.fraction ?? 0) }
    }

    private func add(_ progress: Progress) {
        let id = ObjectIdentifier(progress)
        guard progresses[id] == nil else { return }
        progresses[id] = progress
        downloads.append(Download(id: id, name: Self.name(of: progress), fraction: Self.fraction(of: progress)))
        observations[id] = progress.observe(\.fractionCompleted, options: [.new]) { [weak self] progress, _ in
            DispatchQueue.main.async { self?.update(progress) }
        }
    }

    private func update(_ progress: Progress) {
        let id = ObjectIdentifier(progress)
        guard let index = downloads.firstIndex(where: { $0.id == id }) else { return }
        let fraction = Self.fraction(of: progress)
        // Only publish visible changes (whole percents)
        if let old = downloads[index].fraction, let fraction, Int(old * 100) == Int(fraction * 100) { return }
        downloads[index].fraction = fraction
        downloads[index].name = Self.name(of: progress)
    }

    private func remove(_ progress: Progress) {
        let id = ObjectIdentifier(progress)
        observations[id] = nil
        progresses[id] = nil
        downloads.removeAll { $0.id == id }
        let finished = progress.isFinished || progress.fractionCompleted >= 0.999
        if finished, !progress.isCancelled, let url = progress.fileURL.map(Self.finalURL) {
            onFinished?(url)
        }
    }

    private static func fraction(of progress: Progress) -> Double? {
        progress.isIndeterminate || progress.totalUnitCount <= 0 ? nil : progress.fractionCompleted
    }

    private static func name(of progress: Progress) -> String {
        guard let url = progress.fileURL else { return L("Download") }
        return finalURL(url).lastPathComponent
    }

    /// Browsers download into "name.ext.download" / ".crdownload" / ".part" and rename at the end.
    private static func finalURL(_ url: URL) -> URL {
        let temporary = ["download", "crdownload", "part", "opdownload"]
        return temporary.contains(url.pathExtension.lowercased()) ? url.deletingPathExtension() : url
    }
}
