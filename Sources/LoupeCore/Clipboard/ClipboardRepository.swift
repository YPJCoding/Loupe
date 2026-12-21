import Foundation

/// Async, `Sendable` storage abstraction for clipboard history.
///
/// The production implementation is the SQLite-backed actor in the system layer; this
/// protocol plus ``InMemoryClipboardRepository`` provide a dependency-free stand-in for
/// tests and previews. All methods are `async` so any conformer can serialize access to
/// its underlying storage (actor isolation, SQLite handle, …).
public protocol ClipboardRepository: Sendable {
    /// Loads all records in canonical order (pinned first, then `copiedAt DESC, sortSeq DESC`).
    func loadItems() async throws -> [ClipboardItem]

    /// Inserts a new record or, when a record with the same `contentHash` already exists,
    /// updates its `copiedAt` / `sortSeq` (and refreshed representations) while **preserving
    /// its pinned state**. Returns the persisted record (with assigned `id` / `sortSeq`).
    @discardableResult
    func insertOrUpdate(_ item: ClipboardItem) async throws -> ClipboardItem

    /// Toggles the pinned flag of a record without touching `copiedAt`.
    func setPinned(id: Int64, isPinned: Bool) async throws

    /// Refreshes a record's `copiedAt` and assigns a new monotonically increasing `sortSeq`,
    /// preserving all other fields (pinned state, rich text, image path, etc.).
    /// No-op when `id` does not exist.
    func touch(id: Int64, at date: Date) async throws

    /// Deletes a single record.
    func delete(id: Int64) async throws

    /// Evicts oldest non-pinned records so the total respects `limit` (pinned are exempt).
    func prune(limit: Int) async throws

    /// Deletes every record and all associated on-disk data.
    func deleteAll() async throws
}

/// A simple actor-backed in-memory implementation used by unit tests and previews.
public actor InMemoryClipboardRepository: ClipboardRepository {
    private var items: [ClipboardItem] = []
    private var nextID: Int64 = 1
    private var nextSortSeq: Int64 = 1

    public init() {}

    public func loadItems() async throws -> [ClipboardItem] {
        ClipboardPolicy.ordered(items)
    }

    @discardableResult
    public func insertOrUpdate(_ item: ClipboardItem) async throws -> ClipboardItem {
        let seq = nextSequence()
        if let index = items.firstIndex(where: { $0.contentHash == item.contentHash }) {
            let existing = items[index]
            let updated = ClipboardItem(
                id: existing.id,
                kind: item.kind,
                copiedAt: item.copiedAt,
                sortSeq: seq,
                isPinned: existing.isPinned,
                plainText: item.plainText,
                richTextData: item.richTextData,
                richTextUTI: item.richTextUTI,
                imageRelativePath: item.imageRelativePath,
                imageWidth: item.imageWidth,
                imageHeight: item.imageHeight,
                sourceBundleID: item.sourceBundleID,
                contentHash: item.contentHash,
                byteCount: item.byteCount
            )
            items[index] = updated
            return updated
        }
        let stored = ClipboardItem(
            id: nextID,
            kind: item.kind,
            copiedAt: item.copiedAt,
            sortSeq: seq,
            isPinned: item.isPinned,
            plainText: item.plainText,
            richTextData: item.richTextData,
            richTextUTI: item.richTextUTI,
            imageRelativePath: item.imageRelativePath,
            imageWidth: item.imageWidth,
            imageHeight: item.imageHeight,
            sourceBundleID: item.sourceBundleID,
            contentHash: item.contentHash,
            byteCount: item.byteCount
        )
        nextID += 1
        items.append(stored)
        return stored
    }

    public func setPinned(id: Int64, isPinned: Bool) async throws {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        let existing = items[index]
        items[index] = ClipboardItem(
            id: existing.id,
            kind: existing.kind,
            copiedAt: existing.copiedAt,
            sortSeq: existing.sortSeq,
            isPinned: isPinned,
            plainText: existing.plainText,
            richTextData: existing.richTextData,
            richTextUTI: existing.richTextUTI,
            imageRelativePath: existing.imageRelativePath,
            imageWidth: existing.imageWidth,
            imageHeight: existing.imageHeight,
            sourceBundleID: existing.sourceBundleID,
            contentHash: existing.contentHash,
            byteCount: existing.byteCount
        )
    }

    public func touch(id: Int64, at date: Date = Date()) async throws {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        let existing = items[index]
        let seq = nextSequence()
        items[index] = ClipboardItem(
            id: existing.id,
            kind: existing.kind,
            copiedAt: date,
            sortSeq: seq,
            isPinned: existing.isPinned,
            plainText: existing.plainText,
            richTextData: existing.richTextData,
            richTextUTI: existing.richTextUTI,
            imageRelativePath: existing.imageRelativePath,
            imageWidth: existing.imageWidth,
            imageHeight: existing.imageHeight,
            sourceBundleID: existing.sourceBundleID,
            contentHash: existing.contentHash,
            byteCount: existing.byteCount
        )
    }

    public func delete(id: Int64) async throws {
        items.removeAll { $0.id == id }
    }

    public func prune(limit: Int) async throws {
        let evicted = Set(ClipboardPolicy.evictedIDs(items, limit: limit))
        guard !evicted.isEmpty else { return }
        items.removeAll { evicted.contains($0.id) }
    }

    public func deleteAll() async throws {
        items.removeAll()
        nextID = 1
        nextSortSeq = 1
    }

    private func nextSequence() -> Int64 {
        let seq = nextSortSeq
        nextSortSeq += 1
        return seq
    }
}
