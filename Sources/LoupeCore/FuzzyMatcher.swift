import Foundation

/// Framework-free normalization and fuzzy-matching kernel shared by the launcher
/// (`SearchEngine`) and the clipboard history (`ClipboardSearchModel`).
///
/// This type intentionally has **no AppKit dependency** so `LoupeCore` stays a pure
/// logic module. `SearchEngine` delegates its low-level string helpers here so both
/// features share a single, well-tested implementation.
public enum FuzzyMatcher {
    /// Relative quality of a fuzzy match. Higher is a stronger / more specific match.
    public enum Match: Int, Comparable, Sendable {
        case none = 0
        case subsequence = 1
        case substring = 2
        case wordBoundary = 3
        case pinyinFull = 4
        case pinyinInitials = 5
        case prefix = 6
        case exact = 7

        public static func < (lhs: Match, rhs: Match) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    // MARK: - Normalization kernel

    /// Case / diacritic / width insensitive folding. Keeps the original characters
    /// otherwise so callers can compare on a normalized but still readable form.
    public static func normalize(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    /// Splits an already-normalized string into alphanumeric words.
    public static func words(in normalized: String) -> [String] {
        normalized.split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// Splits raw names on punctuation, whitespace, and camelCase boundaries
    /// (e.g. `WeChat` -> `["we", "chat"]`). Each produced word is normalized.
    public static func words(inRaw raw: String) -> [String] {
        var result: [String] = []
        for token in raw.split(whereSeparator: { !$0.isLetter && !$0.isNumber }) {
            var start = token.startIndex
            var index = token.startIndex
            while index < token.endIndex {
                let next = token.index(after: index)
                if index > start, token[index].isUppercase {
                    let prev = token[token.index(before: index)]
                    if !prev.isUppercase || (next < token.endIndex && token[next].isLowercase) {
                        let part = normalize(String(token[start..<index]))
                        if !part.isEmpty { result.append(part) }
                        start = index
                    }
                }
                index = next
            }
            let tail = normalize(String(token[start..<token.endIndex]))
            if !tail.isEmpty { result.append(tail) }
        }
        return result
    }

    /// Returns `true` when `query` is an in-order subsequence of `name`.
    public static func isSubsequence(_ query: String, of name: String) -> Bool {
        guard !query.isEmpty else { return false }
        var cursor = query.startIndex
        for character in name where character == query[cursor] {
            cursor = query.index(after: cursor)
            if cursor == query.endIndex { return true }
        }
        return false
    }

    // MARK: - Generic text matcher (used by clipboard search)

    /// Maximum number of leading characters inspected when fuzzy-matching free-form text.
    /// Keeps search cheap even for 2 MB clipboard records (avoids pinyin/subsequence scans
    /// over the whole string on the UI path).
    public static let maxMatchTextLength = 4096

    /// Fuzzy-matches an arbitrary `query` against a free-form `text` record.
    ///
    /// Considers, in priority order: exact, prefix, word-boundary, substring
    /// (including whitespace-insensitive), Chinese pinyin (full / initials, only when
    /// the text actually contains non-ASCII characters), and finally subsequence.
    ///
    /// Only the first ``maxMatchTextLength`` characters of `text` are inspected.
    public static func match(_ query: String, in text: String) -> Match {
        let normalizedQuery = normalize(query).trimmingCharacters(in: .whitespacesAndNewlines)
        let compactQuery = normalizedQuery.filter { !$0.isWhitespace }
        guard !normalizedQuery.isEmpty, !compactQuery.isEmpty else { return .none }

        let boundedText = bounded(text, to: maxMatchTextLength)
        let normalizedText = normalize(boundedText)
        if normalizedText == normalizedQuery { return .exact }
        if normalizedText.hasPrefix(normalizedQuery) { return .prefix }

        let queryWords = words(in: normalizedQuery)
        let textWords = words(in: normalizedText)
        if matchesWordBoundary(queryWords: queryWords, textWords: textWords) { return .wordBoundary }

        if normalizedText.contains(normalizedQuery) { return .substring }

        let compactText = normalizedText.filter { !$0.isWhitespace }
        if compactText.contains(compactQuery) { return .substring }

        // Only pay for pinyin analysis when the record actually contains CJK-ish text.
        if boundedText.contains(where: { !$0.isASCII }) {
            let analysis = PinyinHelper.analyze(boundedText)
            if analysis.initials.hasPrefix(compactQuery) { return .pinyinInitials }
            if analysis.full.hasPrefix(compactQuery) { return .pinyinFull }
            if analysis.full.contains(compactQuery) || analysis.initials.contains(compactQuery) { return .substring }
            if isSubsequence(compactQuery, of: analysis.full) || isSubsequence(compactQuery, of: analysis.initials) {
                return .subsequence
            }
        }

        if isSubsequence(compactQuery, of: compactText) { return .subsequence }
        return .none
    }

    /// Convenience boolean wrapper around ``match(_:in:)``.
    public static func matches(_ query: String, in text: String) -> Bool {
        match(query, in: text) != .none
    }

    /// Returns at most `limit` leading characters of `value` (copying only when needed).
    static func bounded(_ value: String, to limit: Int) -> String {
        guard limit > 0 else { return "" }
        guard value.count > limit else { return value }
        return String(value.prefix(limit))
    }

    // MARK: - Word boundary

    private static func matchesWordBoundary(queryWords: [String], textWords: [String]) -> Bool {
        guard !queryWords.isEmpty, !textWords.isEmpty else { return false }
        if queryWords.count == 1 {
            return textWords.contains { $0.hasPrefix(queryWords[0]) }
        }
        // Sequential token prefix match preserves monotonicity when typing multi-word queries.
        var textIndex = 0
        for queryWord in queryWords {
            var matched = false
            while textIndex < textWords.count {
                let candidate = textWords[textIndex]
                textIndex += 1
                if candidate.hasPrefix(queryWord) {
                    matched = true
                    break
                }
            }
            if !matched { return false }
        }
        return true
    }
}
