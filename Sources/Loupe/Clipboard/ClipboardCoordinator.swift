import AppKit
import LoupeCore

/// Top-level `@MainActor` coordinator for clipboard history.
///
/// Owns the business state machine — **enabled & recording** and **disabled (wipe)** —
/// driving the ``ClipboardMonitor`` accordingly. A monotonically increasing ``generation``
/// token invalidates in-flight background work whenever the state changes, preventing stale
/// captures from landing after a disable; in-flight tasks are additionally cancelled on every
/// transition.
@MainActor
public final class ClipboardCoordinator {
    public enum State: Equatable, Sendable {
        case disabled
        case recording
    }

    private let preferences: AppPreferences
    private let repository: ClipboardDatabase
    private let imageStore: ClipboardImageStore
    private let monitor: ClipboardMonitor

    /// In-flight background capture / wipe tasks, cancelled on every transition.
    private var inflightTasks: [UUID: Task<Void, Never>] = [:]

    /// Incremented on every state transition to cancel outstanding async captures.
    public private(set) var generation: UInt64 = 0
    public private(set) var state: State = .disabled

    /// Notified on the main actor when persisted history changes (for UI refresh in later milestones).
    public var onHistoryChanged: (() -> Void)?

    /// Notified on the main actor after a full wipe instead of ``onHistoryChanged``.
    ///
    /// The UI must publish an **empty** list in this case rather than reloading from disk:
    /// a reload would call `openIfNeeded()` and re-create the empty `clipboard.sqlite`,
    /// `Images/` and `Thumbnails/` the wipe just deleted.
    public var onHistoryCleared: (() -> Void)?

    /// Notified on the main actor when a wipe fails after retries (never silently swallowed).
    public var onError: ((Error) -> Void)?

    /// Last wipe error, if any.
    public private(set) var lastError: Error?

    /// Supplies the bundle id of the app that owned the pasteboard content.
    public var sourceBundleIDProvider: () -> String? = {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    }

    public init(
        preferences: AppPreferences,
        repository: ClipboardDatabase,
        imageStore: ClipboardImageStore,
        monitor: ClipboardMonitor
    ) {
        self.preferences = preferences
        self.repository = repository
        self.imageStore = imageStore
        self.monitor = monitor
        self.monitor.onChange = { [weak self] changeCount in
            self?.handleChange(changeCount: changeCount)
        }
    }

    /// Convenience initializer that creates the default ``ClipboardMonitor``.
    public convenience init(
        preferences: AppPreferences,
        repository: ClipboardDatabase,
        imageStore: ClipboardImageStore
    ) {
        self.init(
            preferences: preferences,
            repository: repository,
            imageStore: imageStore,
            monitor: ClipboardMonitor()
        )
    }

    // MARK: - Lifecycle

    /// Applies the persisted preferences at launch (no back-fill on start).
    ///
    /// When the master switch is off but historical data still exists on disk (e.g. left
    /// over from a previous crash), a background cleanup wipes it.
    public func applyPreferences() {
        if preferences.clipboardEnabled {
            transition(to: .recording)
        } else {
            transition(to: .disabled, wipeData: false)
            cleanupStaleDataIfNeeded()
        }
    }

    /// Master switch. Enabling wipes nothing and starts fresh; disabling wipes all data.
    public func setEnabled(_ enabled: Bool) {
        if enabled {
            preferences.clipboardEnabled = true
            transition(to: .recording)
        } else {
            disableAndWipe()
        }
    }

    /// Turns the master switch off and permanently wipes every record + image file.
    ///
    /// Order matters: stop polling → bump `generation` (cancels in-flight captures) → clear
    /// SQLite (and its `-wal` / `-shm`) + `Images/` + `Thumbnails/` → publish an empty list
    /// (never reload, which would rebuild empty storage files) → persist the preference.
    public func disableAndWipe() {
        preferences.clipboardEnabled = false
        transition(to: .disabled, wipeData: true)
    }

    /// Marks the current pasteboard change count as Loupe's own write (auto-paste loop guard).
    public func noteSelfWrittenPasteboard() {
        monitor.ignoreCurrentChangeCount()
    }

    /// Stops polling and closes the SQLite handle (called on app termination).
    public func shutdown() {
        monitor.stop()
        cancelInflightTasks()
        let database = repository
        Task.detached {
            await database.close()
        }
    }

    // MARK: - History access & mutations (UI facing)

    /// Base directory holding `clipboard.sqlite`, `Images/` and `Thumbnails/`.
    public var storagePaths: ClipboardPaths { repository.paths }

    /// Loads the whole history in canonical order (pinned first, then `copiedAt DESC`).
    public func loadHistory() async -> [ClipboardItem] {
        (try? await repository.loadItems()) ?? []
    }

    /// Pins / unpins a single record (never touches `copiedAt`) and notifies observers.
    public func setPinned(id: Int64, isPinned: Bool) async {
        guard state != .disabled else { return }
        do {
            try await repository.setPinned(id: id, isPinned: isPinned)
        } catch {
            return
        }
        onHistoryChanged?()
    }

    /// Deletes one record (no confirmation) and notifies observers.
    public func delete(id: Int64) async {
        guard state != .disabled else { return }
        do {
            try await repository.delete(id: id)
        } catch {
            return
        }
        await cleanupOrphans()
        onHistoryChanged?()
    }

    /// Clears every record and on-disk image while leaving the feature enabled.
    public func clearHistory() {
        generation &+= 1
        cancelInflightTasks()
        let currentGeneration = generation
        enqueue { [weak self] in
            guard let self else { return }
            await self.wipe(generation: currentGeneration)
        }
    }

    /// Writes a record back to the system pasteboard.
    ///
    /// The resulting `changeCount` is immediately marked as Loupe's own write so the monitor
    /// loop guard avoids re-capturing the item (preventing duplicate captures and dropping
    /// original rich-text representations). When recording is active, the item's `copiedAt`
    /// and `sortSeq` are explicitly refreshed via `repository.touch(id:at:)` so it moves back
    /// to the top of its section (pinned or unpinned). Never clears or modifies anything else
    /// on the pasteboard beyond `clearContents()`.
    ///
    /// - Parameter plainTextOnly: drop the rich representation and write the plain string only
    ///   (the default for Return). Pass `false` to keep the original format (`⇧↵` / context menu
    ///   on a record that carries rich text). Ignored for images.
    /// - Returns: `true` when the content was written.
    @discardableResult
    public func copyToPasteboard(item: ClipboardItem, plainTextOnly: Bool = true) -> Bool {
        let pasteboard = NSPasteboard.general
        switch item.kind {
        case .text:
            let text = item.plainText ?? ""
            let rich: (data: Data, type: NSPasteboard.PasteboardType)? = {
                guard !plainTextOnly,
                      let data = item.richTextData,
                      let uti = item.richTextUTI,
                      !uti.isEmpty else { return nil }
                return (data, NSPasteboard.PasteboardType(uti))
            }()
            pasteboard.clearContents()
            if let rich {
                pasteboard.declareTypes([rich.type, .string], owner: nil)
                pasteboard.setData(rich.data, forType: rich.type)
            } else {
                pasteboard.declareTypes([.string], owner: nil)
            }
            pasteboard.setString(text, forType: .string)
        case .image:
            guard let relative = item.imageRelativePath,
                  let data = try? Data(contentsOf: repository.paths.resolve(relative), options: .mappedIfSafe),
                  !data.isEmpty else { return false }
            pasteboard.clearContents()
            pasteboard.declareTypes([.png], owner: nil)
            pasteboard.setData(data, forType: .png)
            // Many AppKit apps paste from `.tiff`; only materialize it for modest images so a
            // 20 MB PNG never forces a huge decode on the main thread.
            if data.count <= 4 * 1024 * 1024,
               let image = NSImage(data: data),
               let tiff = image.tiffRepresentation {
                pasteboard.setData(tiff, forType: .tiff)
            }
        }
        noteSelfWrittenPasteboard()
        if state != .disabled {
            let currentGeneration = generation
            let touchedID = item.id
            let touchedAt = Date()
            enqueue { [weak self] in
                guard let self else { return }
                guard !Task.isCancelled, self.generation == currentGeneration, self.state != .disabled else { return }
                do {
                    try await self.repository.touch(id: touchedID, at: touchedAt)
                } catch {
                    return
                }
                guard self.generation == currentGeneration, self.state != .disabled else { return }
                self.onHistoryChanged?()
            }
        }
        return true
    }

    // MARK: - State machine

    private func transition(to newState: State, wipeData: Bool = false) {
        generation &+= 1
        cancelInflightTasks()
        let previous = state
        state = newState
        switch newState {
        case .recording:
            monitor.start()
        case .disabled:
            monitor.stop()
        }
        if wipeData {
            let currentGeneration = generation
            enqueue { [weak self] in
                guard let self else { return }
                await self.wipe(generation: currentGeneration)
            }
        } else if previous != newState {
            onHistoryChanged?()
        }
    }

    private func cleanupStaleDataIfNeeded() {
        let fileManager = FileManager.default
        let paths = repository.paths
        let hasStaleData = paths.databaseFiles.contains { fileManager.fileExists(atPath: $0.path) }
            || fileManager.fileExists(atPath: paths.imagesDirectory.path)
            || fileManager.fileExists(atPath: paths.thumbnailsDirectory.path)
        guard hasStaleData else { return }
        let currentGeneration = generation
        enqueue { [weak self] in
            guard let self else { return }
            await self.wipe(generation: currentGeneration)
        }
    }

    private func wipe(generation: UInt64) async {
        // Only wipe if this still matches the latest transition (not superseded by a re-enable).
        guard generation == self.generation else { return }
        var attempts = 0
        while true {
            attempts += 1
            do {
                try await repository.deleteAll()
                await imageStore.cleanupOrphans(retainingRelativePaths: [])
                break
            } catch {
                if attempts < 2 { continue }
                lastError = error
                onError?(error)
                return
            }
        }
        guard generation == self.generation else { return }
        // Publish an empty list instead of notifying a reload: reloading would re-open the
        // database and re-create the empty `clipboard.sqlite` + image folders just wiped.
        onHistoryCleared?()
    }

    // MARK: - Capture

    private func handleChange(changeCount: Int) {
        let snapshot = monitor.readSnapshot()
        let currentGeneration = generation
        let sourceBundleID = sourceBundleIDProvider()
        // Capture the timestamp at detection time, not after async work completes.
        let capturedAt = Date()
        enqueueDetached { [weak self] in
            guard let self else { return }
            if let capture = ClipboardPolicy.capture(from: snapshot) {
                await self.persist(
                    capture: capture,
                    generation: currentGeneration,
                    sourceBundleID: sourceBundleID,
                    copiedAt: capturedAt
                )
            }
        }
    }

    private func persist(
        capture: ClipboardCapture,
        generation capturedGeneration: UInt64,
        sourceBundleID: String?,
        copiedAt: Date
    ) async {
        guard capturedGeneration == generation else { return }

        var imageRelativePath: String?
        if case let .image(payload, hash, _) = capture {
            let storedPath: String
            do {
                storedPath = try await imageStore.store(pngData: payload.pngData, contentHash: hash)
            } catch {
                return
            }
            guard capturedGeneration == generation else {
                // State changed while writing: roll back the orphan image file immediately.
                await imageStore.remove(relativePaths: [storedPath])
                return
            }
            imageRelativePath = storedPath
            let thumbnailPath = try? await imageStore.generateThumbnail(
                pngData: payload.pngData,
                contentHash: hash
            )
            guard capturedGeneration == generation else {
                var toRemove = [storedPath]
                if let thumbnailPath { toRemove.append(thumbnailPath) }
                await imageStore.remove(relativePaths: toRemove)
                return
            }
        }

        guard capturedGeneration == generation else {
            if let imageRelativePath {
                await imageStore.remove(relativePaths: [imageRelativePath])
            }
            return
        }

        let item = capture.draftItem(
            copiedAt: copiedAt,
            sourceBundleID: sourceBundleID,
            imageRelativePath: imageRelativePath
        )
        do {
            _ = try await repository.insertOrUpdate(item)
        } catch {
            return
        }

        // Prune only while the capture is still current: a superseded capture must never touch
        // the database (it may just have been wiped, and re-opening it would recreate an empty
        // `clipboard.sqlite`).
        guard capturedGeneration == generation else { return }
        do {
            try await repository.prune(limit: ClipboardPolicy.maxHistoryCount)
        } catch {
            return
        }

        guard capturedGeneration == generation else { return }
        await cleanupOrphans()
        onHistoryChanged?()
    }

    /// Removes image / thumbnail files no longer referenced by any DB row.
    /// Uses the lightweight summary query so large text blobs are never read here.
    private func cleanupOrphans() async {
        guard let summaries = try? await repository.loadSummaries() else { return }
        var retained: Set<String> = []
        for summary in summaries where summary.kind == .image {
            if let path = summary.imageRelativePath {
                retained.insert(path)
            }
            let hex = ClipboardImageStore.hexString(summary.contentHash)
            retained.insert("Images/\(hex).png")
            retained.insert("Thumbnails/\(hex)_84x64@2x.png")
        }
        await imageStore.cleanupOrphans(retainingRelativePaths: retained)
    }

    // MARK: - Task bookkeeping

    private func enqueue(_ operation: @escaping @MainActor @Sendable () async -> Void) {
        let taskID = UUID()
        let task = Task { [weak self] in
            await operation()
            self?.finishTask(id: taskID)
        }
        inflightTasks[taskID] = task
    }

    private func enqueueDetached(_ operation: @escaping @Sendable () async -> Void) {
        let taskID = UUID()
        let task = Task.detached(priority: .utility) { [weak self] in
            await operation()
            await self?.finishTask(id: taskID)
        }
        inflightTasks[taskID] = task
    }

    private func finishTask(id: UUID) {
        inflightTasks.removeValue(forKey: id)
    }

    private func cancelInflightTasks() {
        for task in inflightTasks.values {
            task.cancel()
        }
        inflightTasks.removeAll()
    }
}
