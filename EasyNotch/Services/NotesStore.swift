import AppKit
import Combine

/// A scratchpad in the notch. Saved as plain text in Application Support and
/// can be sent to Apple Notes or copied.
final class NotesStore: ObservableObject {
    @Published var text: String {
        didSet { scheduleSave() }
    }
    @Published private(set) var message: String?

    private var saveWork: DispatchWorkItem?

    static var fileURL: URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("EasyNotch", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("notes.txt")
    }

    init() {
        text = (try? String(contentsOf: Self.fileURL, encoding: .utf8)) ?? ""
    }

    private func scheduleSave() {
        saveWork?.cancel()
        let snapshot = text
        let work = DispatchWorkItem {
            try? snapshot.write(to: Self.fileURL, atomically: true, encoding: .utf8)
        }
        saveWork = work
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    func copy() {
        guard !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        flash(L("Copied"))
    }

    func clear() {
        text = ""
    }

    /// Creates a new note in Apple Notes. The first line becomes the title.
    func sendToAppleNotes() {
        let content = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty else { return }
        let lines = content.components(separatedBy: .newlines)
        let title = lines.first ?? L("Note")
        let html = lines.map { line -> String in
            let escaped = line.replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
            return "<div>\(escaped.isEmpty ? "<br>" : escaped)</div>"
        }.joined()
        let body = html.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let name = title.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let source = """
        tell application "Notes"
            make new note at default account with properties {name:"\(name)", body:"\(body)"}
        end tell
        """
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var error: NSDictionary?
            NSAppleScript(source: source)?.executeAndReturnError(&error)
            DispatchQueue.main.async {
                if let error {
                    self?.flash(error[NSAppleScript.errorMessage] as? String ?? L("Couldn't create the note."))
                } else {
                    self?.flash(L("Saved to Notes"))
                }
            }
        }
    }

    private func flash(_ text: String) {
        message = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            if self?.message == text { self?.message = nil }
        }
    }
}

/// Picks a color anywhere on screen with the system magnifier and copies it as hex.
final class ColorPickerService: ObservableObject {
    @Published private(set) var recent: [NSColor] = []
    private let sampler = NSColorSampler()

    init() {
        recent = (UserDefaults.standard.stringArray(forKey: "pickedColors") ?? []).compactMap(NSColor.init(hex:))
    }

    func pick(completion: @escaping (NSColor?) -> Void) {
        sampler.show { [weak self] color in
            DispatchQueue.main.async {
                guard let self, let color = color?.usingColorSpace(.sRGB) else { completion(nil); return }
                self.copy(color)
                self.recent.removeAll { $0.hexString == color.hexString }
                self.recent.insert(color, at: 0)
                if self.recent.count > 10 { self.recent.removeLast(self.recent.count - 10) }
                UserDefaults.standard.set(self.recent.map(\.hexString), forKey: "pickedColors")
                completion(color)
            }
        }
    }

    func copy(_ color: NSColor, format: Format = .hex) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(format.string(for: color), forType: .string)
    }

    enum Format {
        case hex, rgb
        func string(for color: NSColor) -> String {
            switch self {
            case .hex: return color.hexString
            case .rgb:
                let c = color.usingColorSpace(.sRGB) ?? color
                return "rgb(\(Int((c.redComponent * 255).rounded())), \(Int((c.greenComponent * 255).rounded())), \(Int((c.blueComponent * 255).rounded())))"
            }
        }
    }
}

extension NSColor {
    var hexString: String {
        let c = usingColorSpace(.sRGB) ?? self
        return String(format: "#%02X%02X%02X", Int((c.redComponent * 255).rounded()),
                      Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()))
    }

    convenience init?(hex: String) {
        var value: UInt64 = 0
        let digits = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard digits.count == 6, Scanner(string: digits).scanHexInt64(&value) else { return nil }
        self.init(srgbRed: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
                  blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }
}
