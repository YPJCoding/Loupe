import Foundation

public enum SearchEngine {
    private enum Match: Int {
        case subsequence = 1
        case substring
        case wordBoundary
        case fullPinyin
        case initials
        case namePrefix
        case exact
    }

    public static func search(
        _ query: String,
        in entries: [AppEntry],
        launchCounts: [String: Int] = [:]
    ) -> [AppEntry] {
        let query = normalize(query).trimmingCharacters(in: .whitespacesAndNewlines)
        let compactQuery = query.filter { !$0.isWhitespace }
        guard !query.isEmpty, !compactQuery.isEmpty else { return [] }
        let queryWords = words(in: query)

        return entries.compactMap { entry -> (entry: AppEntry, score: Int)? in
            guard let match = match(query, compactQuery: compactQuery, queryWords: queryWords, entry: entry) else {
                return nil
            }
            let frequency = min(999, max(0, launchCounts[entry.path, default: 0]))
            return (entry, match.rawValue * 1_000 + frequency)
        }.sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            let order = lhs.entry.displayName.localizedStandardCompare(rhs.entry.displayName)
            if order != .orderedSame { return order == .orderedAscending }
            return lhs.entry.path < rhs.entry.path
        }.map(\.entry)
    }

    static func normalize(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    static func words(in normalized: String) -> [String] {
        normalized.split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    private static func match(
        _ query: String,
        compactQuery: String,
        queryWords: [String],
        entry: AppEntry
    ) -> Match? {
        if entry.normalizedDisplayName == query || entry.normalizedFileName == query {
            return .exact
        }
        if entry.normalizedDisplayName.hasPrefix(query) || entry.normalizedFileName.hasPrefix(query) {
            return .namePrefix
        }
        if entry.pinyinInitials.hasPrefix(compactQuery) || entry.englishInitials.hasPrefix(compactQuery) {
            return .initials
        }
        if entry.pinyinFull.hasPrefix(compactQuery) {
            return .fullPinyin
        }
        if matchesWordBoundary(query: query, queryWords: queryWords, entryWords: entry.displayWords)
            || matchesWordBoundary(query: query, queryWords: queryWords, entryWords: entry.fileWords) {
            return .wordBoundary
        }
        if entry.normalizedDisplayName.contains(query)
            || entry.normalizedFileName.contains(query)
            || entry.pinyinFull.contains(compactQuery) {
            return .substring
        }
        if isSubsequence(query, of: entry.normalizedDisplayName)
            || isSubsequence(query, of: entry.normalizedFileName)
            || isSubsequence(compactQuery, of: entry.pinyinFull) {
            return .subsequence
        }
        return nil
    }

    private static func matchesWordBoundary(query: String, queryWords: [String], entryWords: [String]) -> Bool {
        guard !queryWords.isEmpty, !entryWords.isEmpty else { return false }
        if queryWords.count == 1 {
            return entryWords.contains { $0.hasPrefix(query) }
        }
        // Sequential token prefix match preserves monotonicity when typing multi-word queries like "vs co".
        var entryIndex = 0
        for queryWord in queryWords {
            var matched = false
            while entryIndex < entryWords.count {
                let candidate = entryWords[entryIndex]
                entryIndex += 1
                if candidate.hasPrefix(queryWord) {
                    matched = true
                    break
                }
            }
            if !matched { return false }
        }
        return true
    }

    private static func isSubsequence(_ query: String, of name: String) -> Bool {
        guard !query.isEmpty else { return false }
        var cursor = query.startIndex
        for character in name where character == query[cursor] {
            cursor = query.index(after: cursor)
            if cursor == query.endIndex { return true }
        }
        return false
    }
}
