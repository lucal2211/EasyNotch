import Foundation

/// Reports new screenshots (⌘⇧3, ⌘⇧4, ⌘⇧5). Watches the folder macOS saves them to and
/// recognizes them by the screen-capture flag macOS writes into their metadata.
/// (Spotlight queries don't return files from Desktop without folder access, so this reads
/// the folder directly; macOS asks once for access to it.)
final class ScreenshotWatcher {
    var onNew: (([URL]) -> Void)?

    private var source: DispatchSourceFileSystemObject?
    private var known: Set<String> = []
    private var folder: URL?
    private var scanWork: DispatchWorkItem?

    /// The folder set in the Screenshot app's options, Desktop otherwise.
    static var screenshotFolder: URL {
        if let path = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location"),
           !path.isEmpty {
            let expanded = (path as NSString).expandingTildeInPath
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: expanded, isDirectory: &isDirectory), isDirectory.boolValue {
                return URL(fileURLWithPath: expanded, isDirectory: true)
            }
        }
        return FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]
    }

    func start() {
        guard source == nil else { return }
        let folder = Self.screenshotFolder
        self.folder = folder
        known = Set(contents(of: folder))
        let descriptor = open(folder.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .write, queue: .main)
        source.setEventHandler { [weak self] in self?.scheduleScan() }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        self.source = source
    }

    func stop() {
        source?.cancel()
        source = nil
    }

    /// macOS writes a hidden temporary file first and renames it; wait until it settles.
    private func scheduleScan() {
        scanWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.scan() }
        scanWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    private func scan() {
        guard let folder else { return }
        let now = Set(contents(of: folder))
        let added = now.subtracting(known)
        known = now
        let screenshots = added.sorted()
            .map { folder.appendingPathComponent($0) }
            .filter(Self.isScreenshot)
        if !screenshots.isEmpty { onNew?(screenshots) }
    }

    private func contents(of folder: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { !$0.hasPrefix(".") }
    }

    static func isScreenshot(_ url: URL) -> Bool {
        getxattr(url.path, "com.apple.metadata:kMDItemIsScreenCapture", nil, 0, 0, 0) > 0
    }
}
