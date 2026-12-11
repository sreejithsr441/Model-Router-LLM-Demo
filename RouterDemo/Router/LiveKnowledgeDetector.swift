import Foundation

/// Spots prompts that need up-to-date information: news, prices, scores, weather, "what happened today".
/// The classifier can't tell these from wording alone ("What happened in the stock market today?" reads
/// like a simple question), and only a frontier provider with web access can answer them.
///
/// Pattern-based on purpose, like `SensitiveDataDetector`. Tuned on 33 example prompts: it catches news,
/// markets, weather, scores and "latest" questions, and ignores everyday uses of "today"
/// ("Plan my day today", "What should I cook today?") and prompts that supply their own text
/// ("Summarise this article: …").
public struct LiveKnowledgeDetector: Sendable {
    public init() {}

    private static func re(_ p: String) -> NSRegularExpression {
        // swiftlint:disable:next force_try
        try! NSRegularExpression(pattern: p, options: [.caseInsensitive])
    }

    /// Enough on their own.
    static let strong = re(#"\b(news|headlines?|stock market|stock price|share price|sensex|nifty|exchange rate|weather|forecast|live score|scores? (of|in) (the|today|last)|election results?|who won|trending|current price|price of \w+ (today|now)|what happened (today|yesterday|this week|last night|in)|release date of|box office)\b"#)

    /// A time word ...
    static let timeWord = re(#"\b(today|tonight|yesterday|this (morning|week|month|year)|last (night|week)|right now|currently|at the moment|latest|newest|recent(ly)?|so far)\b"#)

    /// ... together with something being looked up.
    static let lookup = re(#"\b(what([’']s| is| are| was| were)? (happening|happened|going on|new)|who (is|are|won|leads?|is leading)|how (did|is|are)\b.{0,40}\b(doing|performing|going|trading)|prices?|rates?|scores?|results?|status|updates?|announce[ds]?|announcements?|launch(ed)?|released?|versions?|models?|open|closed|delayed|cancell?ed)\b"#)

    /// The user supplied the text to work on, so no live data is needed.
    static let providedText = re(#"\b(this|the following|the below|below|attached|pasted) (doc(ument)?|text|email|message|article|paragraph|post|note|file|report|transcript|passage)\b|\b(below|following):|:\s*\S.{40,}"#)

    /// The words that triggered the rule, or nil if the prompt doesn't need live information.
    public func match(in text: String) -> String? {
        let range = NSRange(text.startIndex..., in: text)
        func first(_ r: NSRegularExpression) -> String? {
            guard let m = r.firstMatch(in: text, range: range), let rr = Range(m.range, in: text) else { return nil }
            return String(text[rr])
        }
        if first(Self.providedText) != nil { return nil }
        if let s = first(Self.strong) { return s }
        if let t = first(Self.timeWord), let l = first(Self.lookup) { return "\(t) + \(l)" }
        return nil
    }
}
