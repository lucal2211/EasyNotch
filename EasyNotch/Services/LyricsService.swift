import Foundation
import Combine

/// Time-synced lyrics from LRCLIB (free, open database, no key needed).
final class LyricsService: ObservableObject {
    struct Line: Equatable {
        let time: Double
        let text: String
    }

    @Published private(set) var lines: [Line] = []
    @Published private(set) var isLoading = false

    private var currentKey: String?
    private var cache: [String: [Line]] = [:]
    private var task: Task<Void, Never>?

    /// Loads lyrics when the track changes.
    func update(for track: NowPlayingService.Track?) {
        guard AppSettings.shared.lyricsEnabled, let track, !track.title.isEmpty else {
            currentKey = nil
            lines = []
            return
        }
        let key = "\(track.artist)|\(track.title)"
        guard key != currentKey else { return }
        currentKey = key

        if let cached = cache[key] {
            lines = cached
            return
        }
        lines = []
        task?.cancel()
        isLoading = true
        task = Task { [weak self] in
            let result = await Self.fetch(title: track.title, artist: track.artist, album: track.album, duration: track.duration)
            await self?.apply(result, for: key)
        }
    }

    @MainActor private func apply(_ result: [Line], for key: String) {
        cache[key] = result
        guard currentKey == key else { return }
        lines = result
        isLoading = false
    }

    /// The line being sung at `position` seconds.
    func line(at position: Double) -> String? {
        guard !lines.isEmpty else { return nil }
        var current: Line?
        for line in lines {
            if line.time <= position + 0.3 { current = line } else { break }
        }
        guard let text = current?.text, !text.isEmpty else { return nil }
        return text
    }

    private static func fetch(title: String, artist: String, album: String, duration: Double?) async -> [Line] {
        // Live versions and remasters are usually listed without the suffix
        let cleanTitle = title.replacingOccurrences(of: #"\s*[\(\[][^\)\]]*(live|remaster|version|edit)[^\)\]]*[\)\]]"#,
                                                    with: "", options: [.regularExpression, .caseInsensitive])
        var components = URLComponents(string: "https://lrclib.net/api/get")!
        components.queryItems = [
            .init(name: "track_name", value: cleanTitle),
            .init(name: "artist_name", value: artist),
        ]
        if !album.isEmpty { components.queryItems?.append(.init(name: "album_name", value: album)) }
        if let duration { components.queryItems?.append(.init(name: "duration", value: String(Int(duration.rounded())))) }

        if let lines = await request(components.url!), !lines.isEmpty { return lines }

        // Fall back to a search without album and duration
        var search = URLComponents(string: "https://lrclib.net/api/search")!
        search.queryItems = [.init(name: "track_name", value: cleanTitle), .init(name: "artist_name", value: artist)]
        return await request(search.url!) ?? []
    }

    private static func request(_ url: URL) async -> [Line]? {
        var request = URLRequest(url: url)
        request.setValue("EasyNotch (https://github.com/lucal2211/EasyNotch)", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) else { return nil }

        let record = (json as? [String: Any]) ?? (json as? [[String: Any]])?.first { ($0["syncedLyrics"] as? String) != nil }
        guard let synced = record?["syncedLyrics"] as? String else { return nil }
        return parse(synced)
    }

    /// Parses LRC lines like "[01:23.45] text".
    static func parse(_ lrc: String) -> [Line] {
        var result: [Line] = []
        let pattern = try! NSRegularExpression(pattern: #"\[(\d+):(\d+(?:\.\d+)?)\]"#)
        for raw in lrc.components(separatedBy: .newlines) {
            let range = NSRange(raw.startIndex..., in: raw)
            let matches = pattern.matches(in: raw, range: range)
            guard !matches.isEmpty, let last = matches.last, let textRange = Range(last.range, in: raw) else { continue }
            let text = String(raw[textRange.upperBound...]).trimmingCharacters(in: .whitespaces)
            for match in matches {
                guard let minutes = Range(match.range(at: 1), in: raw).flatMap({ Double(raw[$0]) }),
                      let seconds = Range(match.range(at: 2), in: raw).flatMap({ Double(raw[$0]) }) else { continue }
                result.append(Line(time: minutes * 60 + seconds, text: text))
            }
        }
        return result.sorted { $0.time < $1.time }
    }
}
