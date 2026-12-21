import Foundation

/// Recognizes text that is most likely a password, token or API key, so the clipboard
/// history doesn't keep it. Browsers don't mark copied secrets, so this goes by shape.
enum SecretDetector {
    private static let patterns: [NSRegularExpression] = [
        #"^eyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}$"#,          // JWT
        #"^(sk|pk|rk)[-_](live|test|proj|ant)?[-_]?[A-Za-z0-9_-]{16,}$"#,             // OpenAI, Anthropic, Stripe
        #"^(ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{30,}$"#, #"^github_pat_[A-Za-z0-9_]{40,}$"#, // GitHub
        #"^glpat-[A-Za-z0-9_-]{20,}$"#,                                               // GitLab
        #"^xox[abprs]-[A-Za-z0-9-]{10,}$"#,                                           // Slack
        #"^AKIA[0-9A-Z]{16}$"#, #"^AIza[0-9A-Za-z_-]{35}$"#,                          // AWS, Google
        #"^-----BEGIN [A-Z ]*PRIVATE KEY-----"#,
    ].compactMap { try? NSRegularExpression(pattern: $0) }

    static func looksLikeSecret(_ raw: String) -> Bool {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let range = NSRange(text.startIndex..., in: text)
        if patterns.contains(where: { $0.firstMatch(in: text, range: range) != nil }) { return true }

        // A long single "word" mixing upper case, lower case and digits with high entropy
        guard text.count >= 24, text.count <= 512, !text.contains(where: \.isWhitespace),
              !text.contains("://"), !text.hasPrefix("/"), !text.hasPrefix("~") else { return false }
        let hasUpper = text.contains(where: \.isUppercase)
        let hasLower = text.contains(where: \.isLowercase)
        let hasDigit = text.contains(where: \.isNumber)
        guard hasUpper && hasLower && hasDigit else { return false }
        return entropy(of: text) >= 4.0
    }

    /// Shannon entropy in bits per character.
    private static func entropy(of text: String) -> Double {
        var counts: [Character: Int] = [:]
        for character in text { counts[character, default: 0] += 1 }
        let total = Double(text.count)
        return counts.values.reduce(0) { sum, count in
            let p = Double(count) / total
            return sum - p * log2(p)
        }
    }
}
