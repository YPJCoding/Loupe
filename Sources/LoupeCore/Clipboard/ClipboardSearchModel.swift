import Foundation

/// The clipboard history search state machine.
///
/// Deliberately independent of `LauncherSearchModel`: it never reorders by match score,
/// never mixes in calculator results, and never auto-switches modes. It preserves the
/// canonical ordering (pinned region first, then `copiedAt DESC, sortSeq DESC`) — even
/// during filtering — per the design's "唯一排序规则".
public enum ClipboardSearchModel {
    public struct Snapshot: Equatable, Sendable {
        public let results: [ClipboardItem]
        public let selectedRow: Int?

        public init(results: [ClipboardItem], selectedRow: Int?) {
            self.results = results
            self.selectedRow = selectedRow
        }
    }

    /// Builds the filtered/ordered result list for a query.
    ///
    /// - Empty / whitespace-only query: returns **all** records (text + image), in canonical order.
    /// - Non-empty query: matches **text records only** (images are never OCR'd and are hidden),
    ///   strictly preserving the canonical order (no score-based re-ranking).
    public static func build(
        query: String,
        items: [ClipboardItem],
        previousSelectionID: Int64? = nil,
        visibleRowLimit: Int
    ) -> Snapshot {
        let ordered = ClipboardPolicy.ordered(items)
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered: [ClipboardItem]
        if trimmedQuery.isEmpty {
            filtered = ordered
        } else {
            filtered = ordered.filter { item in
                guard item.kind == .text, let text = item.plainText else { return false }
                return FuzzyMatcher.matches(trimmedQuery, in: text)
            }
        }
        return Snapshot(
            results: filtered,
            selectedRow: resolveSelection(
                previousSelectionID: previousSelectionID,
                results: filtered,
                visibleRowLimit: visibleRowLimit,
                prefersFirstRegularItem: trimmedQuery.isEmpty
            )
        )
    }

    private static func resolveSelection(
        previousSelectionID: Int64?,
        results: [ClipboardItem],
        visibleRowLimit: Int,
        prefersFirstRegularItem: Bool
    ) -> Int? {
        guard visibleRowLimit > 0, !results.isEmpty else { return nil }
        if let previousSelectionID, let preserved = results.firstIndex(where: { $0.id == previousSelectionID }) {
            return preserved
        }
        // Default selection (first summon, empty query): land on the newest non-pinned record so
        // the pinned region at the top never becomes the implicit Return target. A search query
        // keeps selecting the first hit.
        if prefersFirstRegularItem, let firstRegular = results.firstIndex(where: { !$0.isPinned }) {
            return firstRegular
        }
        return 0
    }
}
