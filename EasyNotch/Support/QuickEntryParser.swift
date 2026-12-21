import Foundation

/// Turns short sentences like "Fr 14:00 Lerngruppe" into a title and a date (German and English).
enum QuickEntryParser {
    struct Entry: Equatable {
        var title: String
        var date: Date?
        var duration: TimeInterval?
        var hasTime: Bool
    }

    /// "Morgen 14 Uhr Lernen TM" → title "Lernen TM", tomorrow 14:00.
    static func parse(_ text: String) -> Entry {
        let trimmed = prepare(text.trimmingCharacters(in: .whitespacesAndNewlines))
        let range = NSRange(trimmed.startIndex..., in: trimmed)
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue),
              let match = detector.firstMatch(in: trimmed, range: range),
              let swiftRange = Range(match.range, in: trimmed), let date = match.date else {
            return Entry(title: trimmed, date: nil, duration: nil, hasTime: false)
        }
        let phrase = String(trimmed[swiftRange]).lowercased()
        let hasTime = phrase.range(of: #"\d{1,2}:\d{2}|\d\s*(uhr|h\b|am\b|pm\b|a\.m\.|p\.m\.)|mittag|abend|morgens|noon|evening|night"#,
                                   options: .regularExpression) != nil
        var title = trimmed.replacingCharacters(in: swiftRange, with: " ")
        // Leftover filler words around the date
        title = title.replacingOccurrences(of: #"(?i)(^|\s)(um|am|den|at|on|ab|bis)(?=\s|$)"#, with: " ", options: .regularExpression)
        title = title.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        return Entry(title: title.isEmpty ? L("New Event") : title, date: date,
                          duration: match.duration > 0 ? match.duration : nil, hasTime: hasTime)
    }

    /// Helps the date detector with German: "Fr" → "Freitag", and "am" (on) → "den", which the
    /// detector would otherwise read as English "a.m." ("TM 3 am 12. Februar").
    private static func prepare(_ text: String) -> String {
        guard Locale.current.language.languageCode?.identifier == "de" || text.range(of: #"(?i)\b(uhr|morgen|heute|montag|dienstag|mittwoch|donnerstag|freitag|samstag|sonntag)\b"#, options: .regularExpression) != nil
        else { return text }
        var result = text
        let days = ["mo": "Montag", "di": "Dienstag", "mi": "Mittwoch", "do": "Donnerstag", "fr": "Freitag", "sa": "Samstag", "so": "Sonntag"]
        for (short, long) in days {
            result = result.replacingOccurrences(of: "(?i)\\b\(short)\\.?(?=\\s|$)", with: long, options: .regularExpression)
        }
        return result.replacingOccurrences(of: #"(?i)(?<=\s)am(?=\s+\d|\s+(montag|dienstag|mittwoch|donnerstag|freitag|samstag|sonntag))"#,
                                           with: "den", options: .regularExpression)
    }
}
