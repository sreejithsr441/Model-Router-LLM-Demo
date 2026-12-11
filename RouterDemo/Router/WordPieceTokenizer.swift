import Foundation

/// BERT uncased tokenizer (basic tokenization + WordPiece), matching Hugging Face's
/// `BertTokenizer(do_lower_case=True)` used by all-MiniLM-L6-v2. Loads `vocab.txt` from the model repo.
public struct WordPieceTokenizer: Sendable {
    public let vocab: [String: Int32]
    public let maxLength: Int
    let unk: Int32, cls: Int32, sep: Int32, pad: Int32
    let maxCharsPerWord = 100

    public init(vocabURL: URL, maxLength: Int) throws {
        let text = try String(contentsOf: vocabURL, encoding: .utf8)
        var v: [String: Int32] = [:]
        var i: Int32 = 0
        text.enumerateLines { line, _ in
            if v[line] == nil { v[line] = i }
            i += 1
        }
        try self.init(vocab: v, maxLength: maxLength)
    }

    public init(vocab: [String: Int32], maxLength: Int) throws {
        guard let unk = vocab["[UNK]"], let cls = vocab["[CLS]"], let sep = vocab["[SEP]"], let pad = vocab["[PAD]"] else {
            throw RouterError.invalidVocabulary
        }
        self.vocab = vocab
        self.maxLength = maxLength
        self.unk = unk; self.cls = cls; self.sep = sep; self.pad = pad
    }

    /// Returns fixed-length `input_ids` and `attention_mask` (padded/truncated to `maxLength`).
    public func encode(_ text: String) -> (inputIds: [Int32], attentionMask: [Int32]) {
        var ids: [Int32] = [cls]
        outer: for word in basicTokenize(text) {
            for piece in wordPiece(word) {
                if ids.count >= maxLength - 1 { break outer }
                ids.append(piece)
            }
        }
        ids.append(sep)
        var mask = [Int32](repeating: 1, count: ids.count)
        if ids.count < maxLength {
            ids += [Int32](repeating: pad, count: maxLength - ids.count)
            mask += [Int32](repeating: 0, count: maxLength - mask.count)
        }
        return (ids, mask)
    }

    // MARK: Basic tokenization (clean, lowercase, strip accents, split punctuation and CJK)

    func basicTokenize(_ text: String) -> [String] {
        var cleaned = String.UnicodeScalarView()
        for s in text.unicodeScalars {
            if s.value == 0 || s.value == 0xFFFD || isControl(s) { continue }
            if isWhitespace(s) { cleaned.append(" ") }
            else if isCJK(s) { cleaned.append(" "); cleaned.append(s); cleaned.append(" ") }
            else { cleaned.append(s) }
        }
        var out: [String] = []
        for token in String(cleaned).split(separator: " ", omittingEmptySubsequences: true) {
            let lowered = stripAccents(token.lowercased())
            var current = String.UnicodeScalarView()
            for s in lowered.unicodeScalars {
                if isPunctuation(s) {
                    if !current.isEmpty { out.append(String(current)); current = .init() }
                    out.append(String(Character(s)))
                } else {
                    current.append(s)
                }
            }
            if !current.isEmpty { out.append(String(current)) }
        }
        return out
    }

    func stripAccents(_ s: String) -> String {
        var out = String.UnicodeScalarView()
        for scalar in s.decomposedStringWithCanonicalMapping.unicodeScalars
            where scalar.properties.generalCategory != .nonspacingMark {
            out.append(scalar)
        }
        return String(out)
    }

    // MARK: WordPiece (greedy longest-match-first)

    func wordPiece(_ word: String) -> [Int32] {
        let chars = Array(word.unicodeScalars)
        if chars.count > maxCharsPerWord { return [unk] }
        var pieces: [Int32] = []
        var start = 0
        while start < chars.count {
            var end = chars.count
            var found: Int32? = nil
            while start < end {
                var sub = String(String.UnicodeScalarView(chars[start..<end]))
                if start > 0 { sub = "##" + sub }
                if let id = vocab[sub] { found = id; break }
                end -= 1
            }
            guard let id = found else { return [unk] }
            pieces.append(id)
            start = end
        }
        return pieces
    }

    // MARK: Character classes (same definitions as Hugging Face's BasicTokenizer)

    func isWhitespace(_ s: Unicode.Scalar) -> Bool {
        if s == " " || s == "\t" || s == "\n" || s == "\r" { return true }
        return s.properties.generalCategory == .spaceSeparator
    }

    func isControl(_ s: Unicode.Scalar) -> Bool {
        if s == "\t" || s == "\n" || s == "\r" { return false }
        switch s.properties.generalCategory {
        case .control, .format, .privateUse, .surrogate, .unassigned: return true
        default: return false
        }
    }

    func isPunctuation(_ s: Unicode.Scalar) -> Bool {
        let v = s.value
        if (33...47).contains(v) || (58...64).contains(v) || (91...96).contains(v) || (123...126).contains(v) { return true }
        switch s.properties.generalCategory {
        case .connectorPunctuation, .dashPunctuation, .openPunctuation, .closePunctuation,
             .initialPunctuation, .finalPunctuation, .otherPunctuation:
            return true
        default:
            return false
        }
    }

    func isCJK(_ s: Unicode.Scalar) -> Bool {
        let v = s.value
        return (0x4E00...0x9FFF).contains(v) || (0x3400...0x4DBF).contains(v) || (0x20000...0x2A6DF).contains(v)
            || (0x2A700...0x2B73F).contains(v) || (0x2B740...0x2B81F).contains(v) || (0x2B820...0x2CEAF).contains(v)
            || (0xF900...0xFAFF).contains(v) || (0x2F800...0x2FA1F).contains(v)
    }
}

public enum RouterError: Error, Sendable {
    case invalidVocabulary
    case modelOutputMissing
    case resourceMissing(String)
}
