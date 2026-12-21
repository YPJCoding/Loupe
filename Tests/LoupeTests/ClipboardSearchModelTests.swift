import Foundation
import LoupeCore
import Testing

struct ClipboardSearchModelTests {
    private func textItem(id: Int64, _ text: String, copiedAt: TimeInterval, pinned: Bool = false) -> ClipboardItem {
        ClipboardItem(
            id: id,
            kind: .text,
            copiedAt: Date(timeIntervalSince1970: copiedAt),
            isPinned: pinned,
            plainText: text,
            contentHash: Data("text-\(id)".utf8)
        )
    }

    private func imageItem(id: Int64, copiedAt: TimeInterval, pinned: Bool = false) -> ClipboardItem {
        ClipboardItem(
            id: id,
            kind: .image,
            copiedAt: Date(timeIntervalSince1970: copiedAt),
            isPinned: pinned,
            imageRelativePath: "Images/\(id).png",
            contentHash: Data("image-\(id)".utf8)
        )
    }

    @Test func emptyQueryReturnsAllRecordsInCanonicalOrder() {
        let items = [
            textItem(id: 1, "one", copiedAt: 1),
            imageItem(id: 2, copiedAt: 3),
            textItem(id: 3, "three", copiedAt: 2),
            textItem(id: 4, "pinned", copiedAt: 0, pinned: true)
        ]
        let snapshot = ClipboardSearchModel.build(query: "", items: items, visibleRowLimit: 10)
        #expect(snapshot.results.map(\.id) == [4, 2, 3, 1])
        // Row 0 is the pinned record; the default selection lands on the newest regular one.
        #expect(snapshot.selectedRow == 1)
    }

    @Test func emptyQueryDefaultSelectionSkipsPinnedItems() {
        let items = [
            textItem(id: 1, "newest regular", copiedAt: 5),
            textItem(id: 2, "older regular", copiedAt: 1),
            textItem(id: 3, "pinned one", copiedAt: 9, pinned: true),
            textItem(id: 4, "pinned two", copiedAt: 8, pinned: true)
        ]
        let snapshot = ClipboardSearchModel.build(query: "", items: items, visibleRowLimit: 10)
        #expect(snapshot.results.map(\.id) == [3, 4, 1, 2])
        #expect(snapshot.selectedRow == 2)
    }

    @Test func emptyQueryDefaultSelectionFallsBackToFirstRowWhenEverythingIsPinned() {
        let items = [
            textItem(id: 1, "pinned older", copiedAt: 1, pinned: true),
            textItem(id: 2, "pinned newer", copiedAt: 2, pinned: true)
        ]
        let snapshot = ClipboardSearchModel.build(query: "", items: items, visibleRowLimit: 10)
        #expect(snapshot.results.map(\.id) == [2, 1])
        #expect(snapshot.selectedRow == 0)
    }

    @Test func nonEmptyQueryDefaultSelectionStaysOnFirstHit() {
        let items = [
            textItem(id: 1, "log newest", copiedAt: 3),
            textItem(id: 2, "log pinned", copiedAt: 0, pinned: true)
        ]
        let snapshot = ClipboardSearchModel.build(query: "log", items: items, visibleRowLimit: 10)
        #expect(snapshot.results.map(\.id) == [2, 1])
        #expect(snapshot.selectedRow == 0)
    }

    @Test func previousSelectionIsPreservedEvenWhenItIsPinned() {
        let items = [
            textItem(id: 1, "newest regular", copiedAt: 5),
            textItem(id: 2, "pinned", copiedAt: 1, pinned: true)
        ]
        let snapshot = ClipboardSearchModel.build(
            query: "",
            items: items,
            previousSelectionID: 2,
            visibleRowLimit: 10
        )
        // A pinned previous selection is kept as-is (the default rule never overrides it).
        #expect(snapshot.results.map(\.id) == [2, 1])
        #expect(snapshot.selectedRow == 0)
    }

    @Test func whitespaceOnlyQueryTreatedAsEmpty() {
        let items = [textItem(id: 1, "one", copiedAt: 1), imageItem(id: 2, copiedAt: 2)]
        let snapshot = ClipboardSearchModel.build(query: "   \t\n", items: items, visibleRowLimit: 10)
        #expect(snapshot.results.count == 2)
    }

    @Test func nonEmptyQueryMatchesTextSubstring() {
        let items = [
            textItem(id: 1, "Hello World", copiedAt: 2),
            textItem(id: 2, "goodbye", copiedAt: 1)
        ]
        let snapshot = ClipboardSearchModel.build(query: "hello", items: items, visibleRowLimit: 10)
        #expect(snapshot.results.map(\.id) == [1])
    }

    @Test func pinyinAndInitialsMatchChineseText() {
        let items = [textItem(id: 1, "你好世界", copiedAt: 1), textItem(id: 2, "thank you", copiedAt: 2)]
        #expect(ClipboardSearchModel.build(query: "nihao", items: items, visibleRowLimit: 10).results.map(\.id) == [1])
        #expect(ClipboardSearchModel.build(query: "nhsj", items: items, visibleRowLimit: 10).results.map(\.id) == [1])
        #expect(ClipboardSearchModel.build(query: "shijie", items: items, visibleRowLimit: 10).results.map(\.id) == [1])
    }

    @Test func searchPreservesPinnedThenTimeOrder() {
        let items = [
            textItem(id: 1, "log oldest", copiedAt: 1),
            textItem(id: 2, "log newest", copiedAt: 3),
            textItem(id: 3, "log pinned", copiedAt: 0, pinned: true),
            textItem(id: 4, "unrelated", copiedAt: 5)
        ]
        let snapshot = ClipboardSearchModel.build(query: "log", items: items, visibleRowLimit: 10)
        // Pinned first, then time descending — never re-ranked by match quality.
        #expect(snapshot.results.map(\.id) == [3, 2, 1])
    }

    @Test func imagesAreHiddenForNonEmptyQuery() {
        let items = [
            imageItem(id: 1, copiedAt: 5),
            textItem(id: 2, "match here", copiedAt: 4)
        ]
        let snapshot = ClipboardSearchModel.build(query: "match", items: items, visibleRowLimit: 10)
        #expect(snapshot.results.map(\.id) == [2])
        #expect(!snapshot.results.contains { $0.kind == .image })
    }

    @Test func emptyResultsHaveNoSelection() {
        let items = [textItem(id: 1, "aaa", copiedAt: 1)]
        let snapshot = ClipboardSearchModel.build(query: "zzzzz", items: items, visibleRowLimit: 10)
        #expect(snapshot.results.isEmpty)
        #expect(snapshot.selectedRow == nil)
    }

    @Test func preservesPreviousSelectionWhenStillPresent() {
        let items = [textItem(id: 1, "log a", copiedAt: 3), textItem(id: 2, "log b", copiedAt: 2)]
        let snapshot = ClipboardSearchModel.build(
            query: "log",
            items: items,
            previousSelectionID: 2,
            visibleRowLimit: 10
        )
        #expect(snapshot.selectedRow == 1)
    }

    @Test func matchOnlyScansLeadingWindowForHugeText() {
        #expect(FuzzyMatcher.maxMatchTextLength == 4096)
        // Match within the leading window succeeds.
        let leading = "needle" + String(repeating: "x", count: 10_000)
        #expect(FuzzyMatcher.matches("needle", in: leading))
        // Match beyond the leading window is ignored (keeps 2 MB records cheap to search).
        let trailing = String(repeating: "x", count: 5000) + "needle"
        #expect(!FuzzyMatcher.matches("needle", in: trailing))
    }
}
