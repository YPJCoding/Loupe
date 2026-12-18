import Foundation
import LoupeCore
import Testing

struct LauncherSearchModelTests {
    private let entries = [
        AppEntry(url: URL(filePath: "/Applications/Alpha.app"), displayName: "Alpha", fileName: "Alpha"),
        AppEntry(url: URL(filePath: "/Applications/AlphaTwo.app"), displayName: "AlphaTwo", fileName: "AlphaTwo")
    ]

    @Test func calculatorResultIsPinnedAtTopAndSelectionPreserved() {
        let calc = LauncherSearchModel.build(
            query: "1+2",
            entries: entries,
            launchCounts: [:],
            visibleRowLimit: 8
        )
        #expect(calc.results.first == .calculation(expression: "1+2", value: "3"))
        #expect(calc.selectedRow == 0)

        let second = LauncherResult.application(entries[1])
        let preserved = LauncherSearchModel.build(
            query: "alpha",
            entries: entries,
            launchCounts: [:],
            previousSelection: second,
            visibleRowLimit: 8
        )
        #expect(preserved.selectedRow == 1)
    }

    @Test func zeroVisibleRowLimitPreventsBlindSelectionAndNavigation() {
        let hidden = LauncherSearchModel.build(
            query: "alpha",
            entries: entries,
            launchCounts: [:],
            visibleRowLimit: 0
        )
        #expect(!hidden.results.isEmpty)
        #expect(hidden.selectedRow == nil)
        #expect(LauncherSearchModel.nextSelection(current: nil, offset: 1, count: 2, visibleRowLimit: 0) == nil)
    }

    @Test func nextSelectionWrapsInBothDirections() {
        #expect(LauncherSearchModel.nextSelection(current: 0, offset: -1, count: 3, visibleRowLimit: 8) == 2)
        #expect(LauncherSearchModel.nextSelection(current: 2, offset: 1, count: 3, visibleRowLimit: 8) == 0)
        #expect(LauncherSearchModel.nextSelection(current: nil, offset: 1, count: 3, visibleRowLimit: 8) == 0)
        #expect(LauncherSearchModel.nextSelection(current: nil, offset: -1, count: 3, visibleRowLimit: 8) == 2)
    }
}
