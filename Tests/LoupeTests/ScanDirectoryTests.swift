import Foundation
import LoupeCore
import Testing

struct ScanDirectoryTests {
    @Test func defaultsCoverSystemApplicationsWithoutSeparateUtilitiesRoot() {
        #expect(ScanDirectory.defaults == ["/Applications", "/System/Applications", "~/Applications"])
    }

    @Test func normalizeExpandsHomeAndStandardizesPath() {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        #expect(ScanDirectory.normalize("~/Applications/./Utilities/..") == "\(home)/Applications")
        #expect(ScanDirectory.normalize("/System/Applications/../Applications/") == "/System/Applications")
    }

    @Test func deduplicateKeepsFirstSpellingAndOrder() {
        let homeApplications = ScanDirectory.normalize("~/Applications")
        #expect(ScanDirectory.deduplicate(["~/Applications", "/Applications", homeApplications, "/Applications/."])
            == ["~/Applications", "/Applications"])
    }

    @Test func addingNormalizesPathAndAvoidsExistingEquivalentDirectory() {
        let paths = ScanDirectory.adding("/Custom/./Games/", to: ScanDirectory.defaults)
        #expect(paths == ScanDirectory.defaults + ["/Custom/Games"])
        #expect(ScanDirectory.adding(ScanDirectory.normalize("~/Applications"), to: paths) == paths)
    }

    @Test func removingMatchesEquivalentPathAndSupportsEmptyList() {
        #expect(ScanDirectory.removing("/Custom/../Applications", from: ScanDirectory.defaults)
            == ["/System/Applications", "~/Applications"])
        #expect(ScanDirectory.removing("/Applications/", from: ["/Applications"]).isEmpty)
        #expect(ScanDirectory.removing("/Missing", from: ScanDirectory.defaults) == ScanDirectory.defaults)
    }

    @Test func restoringDefaultsReturnsOriginalRoots() {
        #expect(ScanDirectory.restoringDefaults() == ["/Applications", "/System/Applications", "~/Applications"])
    }

    @Test func rejectsEmptyWhitespaceAndRelativePaths() {
        #expect(ScanDirectory.normalizeValidated("") == nil)
        #expect(ScanDirectory.normalizeValidated("   \t\n ") == nil)
        #expect(ScanDirectory.normalizeValidated("relative/path") == nil)
        #expect(ScanDirectory.normalizeValidated("./Apps") == nil)
        #expect(ScanDirectory.normalize("") == "")
        #expect(ScanDirectory.normalize("relative") == "")

        #expect(ScanDirectory.deduplicate(["", "  ", "relative", "/Applications"]) == ["/Applications"])
        #expect(ScanDirectory.adding("", to: ["/Applications"]) == ["/Applications"])
        #expect(ScanDirectory.adding("foo/bar", to: ["/Applications"]) == ["/Applications"])
    }
}
