import Foundation

public enum LauncherResult: Equatable, Sendable {
    case calculation(expression: String, value: String)
    case application(AppEntry)
}

public struct LauncherSearchSnapshot: Equatable, Sendable {
    public let results: [LauncherResult]
    public let selectedRow: Int?

    public init(results: [LauncherResult], selectedRow: Int?) {
        self.results = results
        self.selectedRow = selectedRow
    }
}

public enum LauncherSearchModel {
    public static func build(
        query: String,
        entries: [AppEntry],
        launchCounts: [String: Int],
        previousSelection: LauncherResult? = nil,
        visibleRowLimit: Int
    ) -> LauncherSearchSnapshot {
        var results = SearchEngine.search(query, in: entries, launchCounts: launchCounts)
            .map(LauncherResult.application)
        if let value = CalculatorEngine.evaluate(query) {
            results.insert(.calculation(expression: query, value: value), at: 0)
        }
        let selectedRow: Int?
        if visibleRowLimit <= 0 || results.isEmpty {
            selectedRow = nil
        } else if let previousSelection, let preserved = results.firstIndex(of: previousSelection) {
            selectedRow = preserved
        } else {
            selectedRow = 0
        }
        return LauncherSearchSnapshot(results: results, selectedRow: selectedRow)
    }

    public static func nextSelection(current: Int?, offset: Int, count: Int, visibleRowLimit: Int) -> Int? {
        guard visibleRowLimit > 0, count > 0 else { return nil }
        guard let current, current >= 0, current < count else {
            return offset >= 0 ? 0 : count - 1
        }
        let remainder = (current + offset) % count
        return remainder >= 0 ? remainder : remainder + count
    }
}
