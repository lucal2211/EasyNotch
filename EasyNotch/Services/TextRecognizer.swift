import AppKit
import Vision

/// Lets the user select a screen area and copies the text in it (on-device OCR).
enum TextRecognizer {
    /// Calls back with the recognized text, or nil if cancelled / nothing found.
    static func captureAndRecognize(completion: @escaping (String?) -> Void) {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("easynotch-ocr-\(UUID().uuidString).png")
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            process.arguments = ["-i", "-x", file.path]   // interactive selection, no sound
            try? process.run()
            process.waitUntilExit()
            defer { try? FileManager.default.removeItem(at: file) }

            guard let image = NSImage(contentsOf: file)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                DispatchQueue.main.async { completion(nil) }
                return
            }

            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.recognitionLanguages = ["de-DE", "en-US"]
            try? VNImageRequestHandler(cgImage: image).perform([request])
            let text = (request.results ?? [])
                .compactMap { $0.topCandidates(1).first?.string }
                .joined(separator: "\n")

            DispatchQueue.main.async {
                guard !text.isEmpty else { completion(nil); return }
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                completion(text)
            }
        }
    }
}
