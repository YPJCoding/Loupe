import Foundation
import LoupeClipboard
import LoupeCore
import Testing

/// The simplified clipboard state machine: **recording** or **disabled**, nothing else.
///
/// `monitor` is created with a one-minute interval so no real pasteboard polling happens
/// while the test drives the transitions.
@MainActor
struct ClipboardCoordinatorTests {
    private struct Harness {
        let coordinator: ClipboardCoordinator
        let database: ClipboardDatabase
        let preferences: AppPreferences
        let paths: ClipboardPaths
        let defaultsSuite: String
    }

    private func makeHarness() -> Harness {
        let base = FileManager.default.temporaryDirectory
            .appending(path: "loupe-coordinator-\(UUID().uuidString)", directoryHint: .isDirectory)
        let suite = "loupe.coordinator.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let preferences = AppPreferences(defaults: defaults)
        let paths = ClipboardPaths(baseDirectory: base)
        let database = ClipboardDatabase(paths: paths)
        let coordinator = ClipboardCoordinator(
            preferences: preferences,
            repository: database,
            imageStore: ClipboardImageStore(baseDirectory: paths.baseDirectory),
            monitor: ClipboardMonitor(interval: 60)
        )
        return Harness(
            coordinator: coordinator,
            database: database,
            preferences: preferences,
            paths: paths,
            defaultsSuite: suite
        )
    }

    private func tearDown(_ harness: Harness) {
        harness.coordinator.shutdown()
        UserDefaults(suiteName: harness.defaultsSuite)?.removePersistentDomain(forName: harness.defaultsSuite)
        try? FileManager.default.removeItem(at: harness.paths.baseDirectory)
    }

    @Test func stateOnlyTogglesBetweenDisabledAndRecording() {
        let harness = makeHarness()
        defer { tearDown(harness) }
        let coordinator = harness.coordinator

        #expect(coordinator.state == .disabled)

        coordinator.applyPreferences()
        #expect(coordinator.state == .disabled)

        coordinator.setEnabled(true)
        #expect(coordinator.state == .recording)
        #expect(harness.preferences.clipboardEnabled)

        coordinator.disableAndWipe()
        #expect(coordinator.state == .disabled)
        #expect(!harness.preferences.clipboardEnabled)

        // Re-enabling starts fresh again without resurrecting any removed state.
        coordinator.setEnabled(true)
        #expect(coordinator.state == .recording)
        coordinator.setEnabled(false)
        #expect(coordinator.state == .disabled)
    }

    /// `disableAndWipe()` publishes an empty history instead of reloading from disk: a reload
    /// would call `openIfNeeded()` and re-create an empty `clipboard.sqlite`, `Images/` and
    /// `Thumbnails/` right after the wipe deleted them.
    @Test func disableAndWipePublishesEmptyWithoutRebuildingStorage() async throws {
        let harness = makeHarness()
        defer { tearDown(harness) }
        let coordinator = harness.coordinator
        let database = harness.database
        let paths = harness.paths

        coordinator.applyPreferences()
        coordinator.setEnabled(true)
        #expect(coordinator.state == .recording)

        _ = try await database.insertOrUpdate(
            ClipboardItem(
                kind: .text,
                copiedAt: Date(),
                plainText: "E2E-wipe",
                contentHash: ClipboardPolicy.textContentHash("E2E-wipe"),
                byteCount: 8
            )
        )
        let storedCount = try await database.count()
        #expect(storedCount == 1)

        var historyChangedCalls = 0
        var historyClearedCalls = 0
        coordinator.onHistoryChanged = { historyChangedCalls += 1 }
        coordinator.onHistoryCleared = { historyClearedCalls += 1 }

        coordinator.disableAndWipe()
        #expect(coordinator.state == .disabled)
        #expect(!harness.preferences.clipboardEnabled)

        var waited = 0
        while historyClearedCalls == 0 && waited < 200 {
            try? await Task.sleep(for: .milliseconds(10))
            waited += 1
        }

        #expect(historyClearedCalls == 1)
        #expect(historyChangedCalls == 0)

        let fileManager = FileManager.default
        #expect(!fileManager.fileExists(atPath: paths.databaseURL.path))
        #expect(!fileManager.fileExists(atPath: paths.journalURL.path))
        #expect(!fileManager.fileExists(atPath: paths.imagesDirectory.path))
        #expect(!fileManager.fileExists(atPath: paths.thumbnailsDirectory.path))
    }
}
