import Foundation
import LoupeCore
import Testing

struct SearchEngineTests {
    @Test func matchPrioritySurvivesLaunchWeight() {
        let exact = app("WX")
        let prefix = app("WX Editor")
        let initials = app("微信", fileName: "WeChat")
        let wordBoundary = app("App-wx")
        let substring = app("mywxtool")
        let fuzzy = app("Window Explorer Xylophone")
        let entries = [fuzzy, substring, wordBoundary, initials, prefix, exact]
        let counts = [fuzzy.path: 10_000, substring.path: 250, prefix.path: 10]

        #expect(
            SearchEngine.search("wx", in: entries, launchCounts: counts)
                == [exact, prefix, initials, wordBoundary, substring, fuzzy]
        )

        let fullPinyinEntry = app("微信", fileName: "WeChat")
        let substringPinyin = app("微信号助手", fileName: "Helper")
        let exactOrder = SearchEngine.search("weixin", in: [substringPinyin, fullPinyinEntry])
        #expect(exactOrder == [fullPinyinEntry, substringPinyin])
    }

    @Test func multiWordQueriesPreserveMonotonicity() {
        let vscode = app("Visual Studio Code")
        let noise = app("Vortex Sound Compressor")
        #expect(SearchEngine.search("vs c", in: [noise, vscode]).contains(vscode))
        let narrowed = SearchEngine.search("vs co", in: [noise, vscode])
        #expect(narrowed.first == vscode)
    }

    @Test func launchCountsBreakTiesAndResistInvalidValues() {
        let first = app("Arc Browser")
        let second = app("Arc Studio")
        let entries = [second, first]
        #expect(SearchEngine.search("arc", in: entries) == [first, second])
        #expect(SearchEngine.search("arc", in: entries, launchCounts: [second.path: 3]) == [second, first])
        #expect(SearchEngine.search("arc", in: entries, launchCounts: [second.path: -50]) == [first, second])
        #expect(SearchEngine.search("arc", in: entries, launchCounts: [first.path: 150, second.path: 500]) == [second, first])
    }

    @Test func pinyinAndEnglishAbbreviationsMatch() {
        let weChat = app("微信", fileName: "WeChat")
        let music = app("网易云音乐")
        let code = app("Visual Studio Code")
        let entries = [weChat, music, code]
        #expect(SearchEngine.search("weiXin", in: entries) == [weChat])
        #expect(SearchEngine.search("wyyy", in: entries) == [music])
        #expect(SearchEngine.search("wyyyy", in: entries) == [music])
        #expect(SearchEngine.search("yinyue", in: entries) == [music])
        #expect(SearchEngine.search("we chat", in: entries) == [weChat])
        #expect(SearchEngine.search("wc", in: entries) == [weChat])
        #expect(SearchEngine.search("vsc", in: entries) == [code])
        #expect(SearchEngine.search("eixin", in: entries) == [weChat])
    }

    @Test func boundaryQueries() {
        let plus = app("C++ Viewer")
        let entries = [plus, app("Notes")]
        #expect(SearchEngine.search("", in: entries).isEmpty)
        #expect(SearchEngine.search(" \t\n", in: entries).isEmpty)
        #expect(SearchEngine.search(" C++ vIeW ", in: entries) == [plus])
        #expect(SearchEngine.search("++", in: entries) == [plus])
        #expect(SearchEngine.search("@#%", in: entries).isEmpty)
        #expect(SearchEngine.search("zzzzz", in: entries).isEmpty)
    }

    @Test func combiningAccentsAndWhitespaceDoNotMatchApplications() {
        let entries = [app("Notes"), app("微信", fileName: "WeChat")]
        #expect(SearchEngine.search("\u{0301} \u{0301}", in: entries).isEmpty)
    }

    @Test func normalizesCombiningAccentsBeforeTrimmingWhitespace() {
        let notes = app("Notes")
        #expect(SearchEngine.search(" \u{0301}notes ", in: [notes]) == [notes])
    }

    private func app(_ displayName: String, fileName: String? = nil) -> AppEntry {
        let fileName = fileName ?? displayName
        return AppEntry(
            url: URL(filePath: "/Applications/\(fileName).app"),
            displayName: displayName,
            fileName: fileName
        )
    }
}
