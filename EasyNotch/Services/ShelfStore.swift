import AppKit
import Combine
import Quartz

/// Files parked in the notch. Only references are stored; the files stay where they are.
final class ShelfStore: ObservableObject, @unchecked Sendable {
    @Published private(set) var items: [URL] = []
    @Published private(set) var isConverting = false
    @Published private(set) var message: String?

    private let key = "shelfItems"

    init() {
        let paths = UserDefaults.standard.stringArray(forKey: key) ?? []
        items = paths.map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    func add(_ urls: [URL]) {
        for url in urls.reversed() where url.isFileURL {
            items.removeAll { $0 == url }
            items.insert(url, at: 0)
        }
        save()
    }

    func remove(_ url: URL) {
        items.removeAll { $0 == url }
        save()
    }

    func clear() {
        items.removeAll()
        save()
    }

    func open(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func airDrop(_ urls: [URL]) {
        guard !urls.isEmpty, let service = NSSharingService(named: .sendViaAirDrop) else { return }
        if service.canPerform(withItems: urls) {
            service.perform(withItems: urls)
        }
    }

    /// Converts files (see FileConverter) and puts the results on the shelf.
    func convert(_ urls: [URL], to target: FileConverter.Target) {
        guard !isConverting else { return }
        isConverting = true
        message = nil
        Task { @MainActor in
            do {
                let results = try await FileConverter.convert(urls, to: target)
                self.add(results)
            } catch {
                self.message = error.localizedDescription
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) { self.message = nil }
            }
            self.isConverting = false
        }
    }

    /// Zips the items next to the first one and puts the archive on the shelf.
    func compress(_ urls: [URL]) {
        guard let first = urls.first else { return }
        let folder = first.deletingLastPathComponent()
        let baseName = urls.count == 1 ? first.deletingPathExtension().lastPathComponent : L("Archive")
        var target = folder.appendingPathComponent("\(baseName).zip")
        var counter = 2
        while FileManager.default.fileExists(atPath: target.path) {
            target = folder.appendingPathComponent("\(baseName) \(counter).zip")
            counter += 1
        }

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let process = Process()
            if urls.count == 1 {
                process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                process.arguments = ["-c", "-k", "--sequesterRsrc", "--keepParent", first.path, target.path]
            } else {
                process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
                process.currentDirectoryURL = folder
                process.arguments = ["-r", "-q", target.path] + urls.map { $0.lastPathComponent }
            }
            try? process.run()
            process.waitUntilExit()
            DispatchQueue.main.async {
                if FileManager.default.fileExists(atPath: target.path) { self?.add([target]) }
            }
        }
    }

    /// Moves or copies the items into a folder the user picks.
    func transfer(_ urls: [URL], move: Bool) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = move ? L("Move Here") : L("Copy Here")
        NSApp.activate()
        guard panel.runModal() == .OK, let folder = panel.url else { return }

        var moved: [(URL, URL)] = []
        for url in urls {
            let target = folder.appendingPathComponent(url.lastPathComponent)
            guard !FileManager.default.fileExists(atPath: target.path) else { continue }
            do {
                if move { try FileManager.default.moveItem(at: url, to: target) }
                else { try FileManager.default.copyItem(at: url, to: target) }
                moved.append((url, target))
            } catch {
                NSAlert(error: error).runModal()
            }
        }
        if move {
            for (old, new) in moved {
                if let index = items.firstIndex(of: old) { items[index] = new }
            }
            save()
        }
    }

    func quickLook(_ url: URL) {
        QuickLook.shared.show([url])
    }

    private func save() {
        UserDefaults.standard.set(items.map(\.path), forKey: key)
    }
}

/// Shows files in the system Quick Look panel.
final class QuickLook: NSObject, QLPreviewPanelDataSource {
    static let shared = QuickLook()
    private var urls: [URL] = []

    func show(_ urls: [URL]) {
        self.urls = urls
        guard let panel = QLPreviewPanel.shared() else { return }
        panel.dataSource = self
        panel.reloadData()
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { urls.count }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        urls[index] as NSURL
    }
}
