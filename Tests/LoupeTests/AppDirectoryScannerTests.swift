import Foundation
import LoupeCore
import Testing

struct AppDirectoryScannerTests {
    private func makeBundle(at url: URL, bundleIdentifier: String? = nil) throws {
        let contents = url.appending(path: "Contents", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let plist = contents.appending(path: "Info.plist")
        let body: String
        if let bundleIdentifier {
            body = "<key>CFBundleIdentifier</key><string>\(bundleIdentifier)</string>"
        } else {
            body = ""
        }
        try "<?xml version=\"1.0\" encoding=\"UTF-8\"?><plist version=\"1.0\"><dict>\(body)</dict></plist>"
            .write(to: plist, atomically: true, encoding: .utf8)
    }

    @Test func scansValidAppsIgnoresFakeAndNestedAppsAndSurvivesSymlinkCycles() throws {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appending(path: "LoupeScannerTest-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? fm.removeItem(at: tempRoot) }
        try fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)

        // Valid app with nested helper app inside Contents
        let mainApp = tempRoot.appending(path: "Demo.app", directoryHint: .isDirectory)
        try makeBundle(at: mainApp)
        let nestedHelper = mainApp.appending(path: "Contents/Helpers/Helper.app", directoryHint: .isDirectory)
        try makeBundle(at: nestedHelper)

        // Fake `.app` directory without Contents/Info.plist
        let fakeApp = tempRoot.appending(path: "NotARealApp.app", directoryHint: .isDirectory)
        try fm.createDirectory(at: fakeApp, withIntermediateDirectories: true)

        // Ordinary file (should be skipped without resolving symlinks)
        try "hello".write(to: tempRoot.appending(path: "readme.txt"), atomically: true, encoding: .utf8)

        // Symlink cycle inside subdirectory
        let sub = tempRoot.appending(path: "Sub", directoryHint: .isDirectory)
        try fm.createDirectory(at: sub, withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: sub.appending(path: "Loop"), withDestinationURL: tempRoot)

        // Homebrew-cask style symlinked app preserves stable symlink path
        let caskStore = fm.temporaryDirectory.appending(path: "LoupeCask-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? fm.removeItem(at: caskStore) }
        let caskTarget = caskStore.appending(path: "1.0.0/CaskTool.app", directoryHint: .isDirectory)
        try makeBundle(at: caskTarget)
        let caskLink = tempRoot.appending(path: "CaskTool.app")
        try fm.createSymbolicLink(at: caskLink, withDestinationURL: caskTarget)

        let first = AppDirectoryScanner.refreshRoot(tempRoot.path, previous: nil, force: false)
        #expect(first.changed == true)
        let merged = AppDirectoryScanner.mergedEntries(roots: [tempRoot.path], index: [tempRoot.path: first.index])
        let names = merged.map(\.fileName)
        #expect(names.contains("Demo"))
        #expect(names.contains("CaskTool"))
        #expect(!names.contains("Helper"))
        #expect(!names.contains("NotARealApp"))

        let caskEntry = merged.first { $0.fileName == "CaskTool" }
        #expect(caskEntry?.path == caskLink.standardizedFileURL.path)

        // Second refresh without changes hits cache
        let second = AppDirectoryScanner.refreshRoot(tempRoot.path, previous: first.index, force: false)
        #expect(second.changed == false)

        // In-place Info.plist modification invalidates cache even when parent directory mtime is untouched
        let infoPlist = mainApp.appending(path: "Contents/Info.plist")
        let futureDate = Date().addingTimeInterval(60)
        try fm.setAttributes([.modificationDate: futureDate], ofItemAtPath: infoPlist.path)
        let third = AppDirectoryScanner.refreshRoot(tempRoot.path, previous: first.index, force: false)
        #expect(third.changed == true)
    }

    @Test func missingDirectoryDoesNotCacheFalseCleanState() throws {
        let fm = FileManager.default
        let missingRoot = fm.temporaryDirectory.appending(path: "LoupeMissing-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? fm.removeItem(at: missingRoot) }

        let first = AppDirectoryScanner.refreshRoot(missingRoot.path, previous: nil, force: false)
        #expect(first.index.entries.isEmpty)

        // Once the directory appears with an app, non-force refresh must re-scan and discover it.
        try makeBundle(at: missingRoot.appending(path: "LateApp.app", directoryHint: .isDirectory))
        let second = AppDirectoryScanner.refreshRoot(missingRoot.path, previous: first.index, force: false)
        #expect(second.changed == true)
        #expect(second.index.entries.values.map(\.fileName) == ["LateApp"])
    }

    @Test func excludesSelfByBundleIdentifierAndBundleURL() throws {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appending(path: "LoupeSelfExclude-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? fm.removeItem(at: tempRoot) }
        try fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)

        let selfByID = tempRoot.appending(path: "Loupe.app", directoryHint: .isDirectory)
        try makeBundle(at: selfByID, bundleIdentifier: "io.github.ypjcoding.loupe")
        let selfByPath = tempRoot.appending(path: "LoupeDev.app", directoryHint: .isDirectory)
        try makeBundle(at: selfByPath)
        let otherApp = tempRoot.appending(path: "Safari.app", directoryHint: .isDirectory)
        try makeBundle(at: otherApp, bundleIdentifier: "com.apple.Safari")

        let result = AppDirectoryScanner.refreshRoot(
            tempRoot.path,
            previous: nil,
            force: false,
            excludedBundleIDs: ["io.github.ypjcoding.loupe"],
            excludedBundleURLs: [selfByPath]
        )
        let names = result.index.entries.values.map(\.fileName)
        #expect(names == ["Safari"])

        // Changing exclusion parameters invalidates the cached index even when files are untouched.
        let unfiltered = AppDirectoryScanner.refreshRoot(
            tempRoot.path,
            previous: result.index,
            force: false
        )
        #expect(unfiltered.changed == true)
        #expect(Set(unfiltered.index.entries.values.map(\.fileName)) == ["Loupe", "LoupeDev", "Safari"])
    }
}
