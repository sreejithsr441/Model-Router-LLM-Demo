import Foundation

/// Fast, on-device check for personal or financial data that shouldn't leave Apple's privacy
/// boundary (on-device / Private Cloud Compute). Pattern-based on purpose: predictable and auditable.
/// Extend `extraPatterns` with your app's own identifiers (account numbers, patient IDs, ...).
public struct SensitiveDataDetector: Sendable {
    public enum Kind: String, Sendable { case email, phone, cardNumber, iban, usSSN, secret, custom }

    public var extraPatterns: [NSRegularExpression]

    public init(extraPatterns: [NSRegularExpression] = []) {
        self.extraPatterns = extraPatterns
    }

    static let patterns: [(Kind, NSRegularExpression)] = {
        func re(_ p: String) -> NSRegularExpression {
            // swiftlint:disable:next force_try
            try! NSRegularExpression(pattern: p, options: [.caseInsensitive])
        }
        return [
            (.email, re(#"[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}"#)),
            (.iban, re(#"\b[A-Z]{2}\d{2}(?:\s?[A-Z0-9]{4}){3,7}(?:\s?[A-Z0-9]{1,3})?\b"#)),
            (.usSSN, re(#"\b\d{3}-\d{2}-\d{4}\b"#)),
            (.secret, re(#"\b(?:password|passcode|pin|api[_ -]?key|secret key|private key|token)\s*(?:is|:|=)\s*\S{4,}"#)),
        ]
    }()

    static let cardCandidate = try! NSRegularExpression(pattern: #"\b(?:\d[ -]?){13,19}\b"#)
    /// Digit runs with phone-style separators; counted as a phone number if they hold 10–15 digits.
    static let phoneCandidate = try! NSRegularExpression(pattern: #"\+?\(?\d[\d\s().-]{8,}\d"#)

    /// The kinds of sensitive data found (empty if none).
    public func detect(in text: String) -> Set<Kind> {
        var found = Set<Kind>()
        let range = NSRange(text.startIndex..., in: text)
        for (kind, regex) in Self.patterns where regex.firstMatch(in: text, range: range) != nil {
            found.insert(kind)
        }
        for m in Self.cardCandidate.matches(in: text, range: range) {
            if let r = Range(m.range, in: text), Self.passesLuhn(String(text[r])) {
                found.insert(.cardNumber)
                break
            }
        }
        for m in Self.phoneCandidate.matches(in: text, range: range) {
            if let r = Range(m.range, in: text) {
                let digits = text[r].filter(\.isNumber).count
                if (10...15).contains(digits) { found.insert(.phone); break }
            }
        }
        if extraPatterns.contains(where: { $0.firstMatch(in: text, range: range) != nil }) {
            found.insert(.custom)
        }
        return found
    }

    static func passesLuhn(_ s: String) -> Bool {
        let digits = s.compactMap { $0.wholeNumberValue }
        guard (13...19).contains(digits.count) else { return false }
        var sum = 0
        for (i, d) in digits.reversed().enumerated() {
            if i % 2 == 1 { let x = d * 2; sum += x > 9 ? x - 9 : x } else { sum += d }
        }
        return sum % 10 == 0
    }
}
