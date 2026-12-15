import AppKit
import AVFoundation
import PDFKit
import ImageIO
import UniformTypeIdentifiers

/// Converts files on the shelf. Results are written next to the original (or to Downloads
/// when that folder isn't writable) and never overwrite an existing file.
enum FileConverter {
    enum Target: String, CaseIterable, Identifiable {
        case jpeg, png, heic, halfSize, pdf, pdfToImages, mp4, gif, m4a

        var id: String { rawValue }

        var title: String {
            switch self {
            case .jpeg: return L("JPEG")
            case .png: return L("PNG")
            case .heic: return L("HEIC")
            case .halfSize: return L("Half the size")
            case .pdf: return L("PDF")
            case .pdfToImages: return L("Pages as PNG")
            case .mp4: return L("MP4 (H.264)")
            case .gif: return L("GIF")
            case .m4a: return L("Audio only (M4A)")
            }
        }
    }

    enum Kind { case image, pdf, video, audio, other }

    static func kind(of url: URL) -> Kind {
        guard let type = UTType(filenameExtension: url.pathExtension.lowercased()) else { return .other }
        if type.conforms(to: .pdf) { return .pdf }
        if type.conforms(to: .image) { return .image }
        if type.conforms(to: .movie) || type.conforms(to: .video) { return .video }
        if type.conforms(to: .audio) { return .audio }
        return .other
    }

    /// The conversions that make sense for these files (all files need to be of one kind).
    static func targets(for urls: [URL]) -> [Target] {
        let kinds = Set(urls.map(kind(of:)))
        guard kinds.count == 1, let kind = kinds.first else { return [] }
        let ext = Set(urls.map { $0.pathExtension.lowercased() })
        switch kind {
        case .image:
            var list: [Target] = []
            if ext != ["jpg"] && ext != ["jpeg"] { list.append(.jpeg) }
            if ext != ["png"] { list.append(.png) }
            if ext != ["heic"] { list.append(.heic) }
            return list + [.halfSize, .pdf]
        case .pdf: return [.pdfToImages]
        case .video: return [.mp4, .gif, .m4a]
        case .audio: return ext == ["m4a"] ? [] : [.m4a]
        case .other: return []
        }
    }

    /// Runs the conversion and returns the new files.
    static func convert(_ urls: [URL], to target: Target) async throws -> [URL] {
        switch target {
        case .jpeg: return try urls.map { try convertImage($0, type: .jpeg, ext: "jpg") }
        case .png: return try urls.map { try convertImage($0, type: .png, ext: "png") }
        case .heic: return try urls.map { try convertImage($0, type: .heic, ext: "heic") }
        case .halfSize: return try urls.map { try convertImage($0, type: nil, ext: nil, scale: 0.5) }
        case .pdf: return [try imagesToPDF(urls)]
        case .pdfToImages: return try urls.flatMap { try pdfToImages($0) }
        case .mp4:
            var results: [URL] = []
            for url in urls { results.append(try await export(url, preset: AVAssetExportPresetHighestQuality, type: .mp4, ext: "mp4")) }
            return results
        case .m4a:
            var results: [URL] = []
            for url in urls { results.append(try await export(url, preset: AVAssetExportPresetAppleM4A, type: .m4a, ext: "m4a")) }
            return results
        case .gif:
            var results: [URL] = []
            for url in urls { results.append(try await videoToGIF(url)) }
            return results
        }
    }

    // MARK: Images

    private static func convertImage(_ url: URL, type: UTType?, ext: String?, scale: CGFloat = 1) throws -> URL {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let sourceType = CGImageSourceGetType(source) else { throw failure(url) }
        let outType = type?.identifier as CFString? ?? sourceType
        let outExt = ext ?? url.pathExtension
        let suffix = scale < 1 ? " " + L("small") : ""
        let target = destination(for: url, name: url.deletingPathExtension().lastPathComponent + suffix, ext: outExt)
        guard let dest = CGImageDestinationCreateWithURL(target as CFURL, outType, 1, nil) else { throw failure(url) }

        var options: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.9]
        if scale < 1 {
            let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
            let width = props?[kCGImagePropertyPixelWidth] as? CGFloat ?? 2000
            let height = props?[kCGImagePropertyPixelHeight] as? CGFloat ?? 2000
            let thumbOptions: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: max(width, height) * scale,
            ]
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary) else { throw failure(url) }
            CGImageDestinationAddImage(dest, image, options as CFDictionary)
        } else {
            // Keep metadata (and orientation) of the original
            options[kCGImageDestinationMergeMetadata] = true
            CGImageDestinationAddImageFromSource(dest, source, 0, options as CFDictionary)
        }
        guard CGImageDestinationFinalize(dest) else { throw failure(url) }
        return target
    }

    private static func imagesToPDF(_ urls: [URL]) throws -> URL {
        guard let first = urls.first else { throw failure(nil) }
        let document = PDFDocument()
        for url in urls {
            guard let image = NSImage(contentsOf: url), let page = PDFPage(image: image) else { throw failure(url) }
            document.insert(page, at: document.pageCount)
        }
        let name = urls.count == 1 ? first.deletingPathExtension().lastPathComponent : L("Images")
        let target = destination(for: first, name: name, ext: "pdf")
        guard document.write(to: target) else { throw failure(first) }
        return target
    }

    private static func pdfToImages(_ url: URL) throws -> [URL] {
        guard let document = PDFDocument(url: url), document.pageCount > 0 else { throw failure(url) }
        var results: [URL] = []
        let base = url.deletingPathExtension().lastPathComponent
        for index in 0..<min(document.pageCount, 200) {
            guard let page = document.page(at: index) else { continue }
            let bounds = page.bounds(for: .mediaBox)
            // Twice the page size (sharp text), but at most 3000 px on the long side
            let scale = min(2, 3000 / max(bounds.width, bounds.height, 1))
            let image = page.thumbnail(of: CGSize(width: bounds.width * scale, height: bounds.height * scale), for: .mediaBox)
            guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { continue }
            let name = document.pageCount == 1 ? base : "\(base) \(index + 1)"
            let target = destination(for: url, name: name, ext: "png")
            guard let dest = CGImageDestinationCreateWithURL(target as CFURL, UTType.png.identifier as CFString, 1, nil) else { continue }
            CGImageDestinationAddImage(dest, cg, nil)
            if CGImageDestinationFinalize(dest) { results.append(target) }
        }
        if results.isEmpty { throw failure(url) }
        return results
    }

    // MARK: Video and audio

    private static func export(_ url: URL, preset: String, type: AVFileType, ext: String) async throws -> URL {
        let asset = AVURLAsset(url: url)
        if type == .m4a, try await asset.loadTracks(withMediaType: .audio).isEmpty {
            throw NSError(domain: "EasyNotch", code: 11, userInfo: [NSLocalizedDescriptionKey:
                LF("%@ has no sound.", url.lastPathComponent)])
        }
        guard let session = AVAssetExportSession(asset: asset, presetName: preset) else { throw failure(url) }
        let target = destination(for: url, name: url.deletingPathExtension().lastPathComponent, ext: ext)
        try await session.export(to: target, as: type)
        return target
    }

    /// Up to 15 seconds at 12 frames per second, 480 px wide.
    private static func videoToGIF(_ url: URL) async throws -> URL {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        guard duration > 0 else { throw failure(url) }
        let fps = 12.0
        let length = min(duration, 15)
        let count = max(1, Int(length * fps))

        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 480, height: 480)
        generator.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 30)
        generator.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 30)

        let target = destination(for: url, name: url.deletingPathExtension().lastPathComponent, ext: "gif")
        guard let dest = CGImageDestinationCreateWithURL(target as CFURL, UTType.gif.identifier as CFString, count, nil) else {
            throw failure(url)
        }
        CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        let frameProperties = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 1 / fps]] as CFDictionary
        for index in 0..<count {
            let time = CMTime(seconds: Double(index) / fps, preferredTimescale: 600)
            let (image, _) = try await generator.image(at: time)
            CGImageDestinationAddImage(dest, image, frameProperties)
        }
        guard CGImageDestinationFinalize(dest) else { throw failure(url) }
        return target
    }

    // MARK: Helpers

    /// "name.ext" next to the source, or "name 2.ext" … if it exists. Downloads if the folder is read-only.
    static func destination(for source: URL, name: String, ext: String) -> URL {
        var folder = source.deletingLastPathComponent()
        if !FileManager.default.isWritableFile(atPath: folder.path) {
            folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        }
        var target = folder.appendingPathComponent(name).appendingPathExtension(ext)
        var counter = 2
        while FileManager.default.fileExists(atPath: target.path) {
            target = folder.appendingPathComponent("\(name) \(counter)").appendingPathExtension(ext)
            counter += 1
        }
        return target
    }

    private static func failure(_ url: URL?) -> NSError {
        NSError(domain: "EasyNotch", code: 10, userInfo: [NSLocalizedDescriptionKey:
            LF("Couldn't convert %@.", url?.lastPathComponent ?? L("the files"))])
    }
}
