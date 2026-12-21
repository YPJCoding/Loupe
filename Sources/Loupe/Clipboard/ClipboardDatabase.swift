import Foundation
import LoupeCore
import SQLite3

/// Errors surfaced by ``ClipboardDatabase``.
public enum ClipboardDatabaseError: Error, Equatable {
    case notOpen
    case openFailed(code: Int32)
    case prepareFailed(code: Int32, message: String)
    case sql(code: Int32, message: String)
}

/// Actor that owns the SQLite database and all clipboard file I/O.
///
/// Uses the system `SQLite3` (zero third-party dependencies), WAL journaling, `0700`
/// directories, `0600` files, and excludes the whole tree from Time Machine backups.
/// Conforms to `ClipboardRepository` so the coordinator is storage-agnostic.
public actor ClipboardDatabase: ClipboardRepository {
    public nonisolated let paths: ClipboardPaths
    private var db: OpaquePointer?

    private static let selectColumns = """
    id, kind, copied_at, sort_seq, is_pinned, plain_text, rich_text_data, rich_text_uti, \
    image_path, image_width, image_height, source_bundle_id, content_hash, byte_count
    """

    public init(baseDirectory: URL) {
        self.paths = ClipboardPaths(baseDirectory: baseDirectory)
    }

    public init(paths: ClipboardPaths) {
        self.paths = paths
    }

    // MARK: - ClipboardRepository

    public func loadItems() async throws -> [ClipboardItem] {
        try openIfNeeded()
        return try fetchItems()
    }

    /// Lightweight projection (no `plain_text` / `rich_text_data` blobs) used by pruning
    /// and orphan cleanup so hot paths never scan large columns.
    public func loadSummaries() async throws -> [ClipboardItemSummary] {
        try openIfNeeded()
        return try fetchSummaries()
    }

    @discardableResult
    public func insertOrUpdate(_ item: ClipboardItem) async throws -> ClipboardItem {
        try openIfNeeded()
        var storedID: Int64 = 0
        try withTransaction {
            let seq = try nextSortSequence()
            let existing = try existingID(forHash: item.contentHash)
            if let existing {
                try updateItem(item, id: existing, seq: seq)
                storedID = existing
            } else {
                storedID = try insertItem(item, seq: seq)
            }
        }
        try hardenFilePermissions()
        guard let stored = try firstItem(whereID: storedID) else {
            throw ClipboardDatabaseError.notOpen
        }
        return stored
    }

    public func setPinned(id: Int64, isPinned: Bool) async throws {
        try openIfNeeded()
        let stmt = try prepare("UPDATE clipboard_items SET is_pinned = ? WHERE id = ?;")
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int(stmt, 1, isPinned ? 1 : 0)
        sqlite3_bind_int64(stmt, 2, id)
        try step(stmt)
    }

    public func touch(id: Int64, at date: Date = Date()) async throws {
        guard !Task.isCancelled else { return }
        if db == nil && !FileManager.default.fileExists(atPath: paths.databaseURL.path) {
            return
        }
        try openIfNeeded()
        try withTransaction {
            let seq = try nextSortSequence()
            let stmt = try prepare(
                "UPDATE clipboard_items SET copied_at = ?, sort_seq = ? WHERE id = ?;"
            )
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_double(stmt, 1, date.timeIntervalSince1970)
            sqlite3_bind_int64(stmt, 2, seq)
            sqlite3_bind_int64(stmt, 3, id)
            try step(stmt)
        }
    }

    public func delete(id: Int64) async throws {
        try openIfNeeded()
        try deleteRow(id: id)
    }

    public func prune(limit: Int) async throws {
        try openIfNeeded()
        var didDelete = false
        try withTransaction {
            let summaries = try fetchSummaries()
            let evicted = ClipboardPolicy.evictedIDs(summaries, limit: limit)
            guard !evicted.isEmpty else { return }
            for id in evicted {
                try deleteRow(id: id)
            }
            didDelete = true
        }
        if didDelete {
            try hardenFilePermissions()
        }
    }

    public func deleteAll() async throws {
        closeHandle()
        let fileManager = FileManager.default
        for url in paths.databaseFiles {
            try? fileManager.removeItem(at: url)
        }
        try? fileManager.removeItem(at: paths.imagesDirectory)
        try? fileManager.removeItem(at: paths.thumbnailsDirectory)
    }

    /// Convenience count used by tests / UI.
    public func count() async throws -> Int {
        try openIfNeeded()
        let stmt = try prepare("SELECT COUNT(*) FROM clipboard_items;")
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else { return 0 }
        return Int(sqlite3_column_int64(stmt, 0))
    }

    /// Closes the underlying handle (safe to call multiple times).
    public func close() {
        closeHandle()
    }

    // MARK: - Setup

    private func openIfNeeded() throws {
        guard db == nil else { return }
        try prepareDirectories()
        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        let status = sqlite3_open_v2(paths.databaseURL.path, &handle, flags, nil)
        guard status == SQLITE_OK, let handle else {
            if let handle { sqlite3_close_v2(handle) }
            throw ClipboardDatabaseError.openFailed(code: status)
        }
        // Only publish the handle to `self.db` once every PRAGMA and schema step succeeds.
        do {
            try execute(on: handle, "PRAGMA journal_mode = WAL;")
            try execute(on: handle, "PRAGMA synchronous = NORMAL;")
            try execute(on: handle, "PRAGMA busy_timeout = 5000;")
            try createSchema(on: handle)
        } catch {
            sqlite3_close_v2(handle)
            throw error
        }
        db = handle
        try hardenFilePermissions()
        excludeFromBackup()
    }

    private func createSchema(on handle: OpaquePointer) throws {
        try execute(on: handle, """
        CREATE TABLE IF NOT EXISTS clipboard_items (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            kind TEXT NOT NULL,
            copied_at REAL NOT NULL,
            sort_seq INTEGER NOT NULL,
            is_pinned INTEGER NOT NULL DEFAULT 0,
            plain_text TEXT,
            rich_text_data BLOB,
            rich_text_uti TEXT,
            image_path TEXT,
            image_width INTEGER,
            image_height INTEGER,
            source_bundle_id TEXT,
            content_hash BLOB NOT NULL UNIQUE,
            byte_count INTEGER NOT NULL DEFAULT 0
        );
        """)
        try execute(on: handle, """
        CREATE INDEX IF NOT EXISTS idx_clipboard_order
        ON clipboard_items(is_pinned DESC, copied_at DESC, sort_seq DESC);
        """)
    }

    private func closeHandle() {
        if let db {
            sqlite3_close_v2(db)
            self.db = nil
        }
    }

    // MARK: - Query helpers

    private func fetchItems() throws -> [ClipboardItem] {
        let stmt = try prepare("""
        SELECT \(Self.selectColumns) FROM clipboard_items
        ORDER BY is_pinned DESC, copied_at DESC, sort_seq DESC;
        """)
        defer { sqlite3_finalize(stmt) }
        var items: [ClipboardItem] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            items.append(rowToItem(stmt))
        }
        return items
    }

    private static let summaryColumns = "id, kind, copied_at, sort_seq, is_pinned, image_path, content_hash"

    /// Loads only lightweight columns (id / kind / time / pin / image path / hash) —
    /// deliberately excludes `plain_text` and `rich_text_data` BLOBs.
    private func fetchSummaries() throws -> [ClipboardItemSummary] {
        let stmt = try prepare("""
        SELECT \(Self.summaryColumns) FROM clipboard_items
        ORDER BY is_pinned DESC, copied_at DESC, sort_seq DESC;
        """)
        defer { sqlite3_finalize(stmt) }
        var summaries: [ClipboardItemSummary] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            summaries.append(rowToSummary(stmt))
        }
        return summaries
    }

    private func rowToSummary(_ stmt: OpaquePointer) -> ClipboardItemSummary {
        let kind = stringColumn(stmt, 1).flatMap(ClipboardItemKind.init(rawValue:)) ?? .text
        return ClipboardItemSummary(
            id: sqlite3_column_int64(stmt, 0),
            kind: kind,
            copiedAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 2)),
            sortSeq: sqlite3_column_int64(stmt, 3),
            isPinned: sqlite3_column_int(stmt, 4) != 0,
            imageRelativePath: stringColumn(stmt, 5),
            contentHash: blobColumn(stmt, 6) ?? Data()
        )
    }

    private func firstItem(whereID id: Int64) throws -> ClipboardItem? {
        let stmt = try prepare("SELECT \(Self.selectColumns) FROM clipboard_items WHERE id = ? LIMIT 1;")
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, id)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        return rowToItem(stmt)
    }

    private func existingID(forHash hash: Data) throws -> Int64? {
        let stmt = try prepare("SELECT id FROM clipboard_items WHERE content_hash = ? LIMIT 1;")
        defer { sqlite3_finalize(stmt) }
        bindBlob(stmt, 1, hash)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        return sqlite3_column_int64(stmt, 0)
    }

    private func nextSortSequence() throws -> Int64 {
        let stmt = try prepare("SELECT COALESCE(MAX(sort_seq), 0) + 1 FROM clipboard_items;")
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else { return 1 }
        return sqlite3_column_int64(stmt, 0)
    }

    private func deleteRow(id: Int64) throws {
        let stmt = try prepare("DELETE FROM clipboard_items WHERE id = ?;")
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, id)
        try step(stmt)
    }

    private func insertItem(_ item: ClipboardItem, seq: Int64) throws -> Int64 {
        let sql = """
        INSERT INTO clipboard_items
        (kind, copied_at, sort_seq, is_pinned, plain_text, rich_text_data, rich_text_uti,
         image_path, image_width, image_height, source_bundle_id, content_hash, byte_count)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
        """
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, item.kind.rawValue)
        sqlite3_bind_double(stmt, 2, item.copiedAt.timeIntervalSince1970)
        sqlite3_bind_int64(stmt, 3, seq)
        sqlite3_bind_int(stmt, 4, item.isPinned ? 1 : 0)
        bindText(stmt, 5, item.plainText)
        bindBlob(stmt, 6, item.richTextData)
        bindText(stmt, 7, item.richTextUTI)
        bindText(stmt, 8, item.imageRelativePath)
        bindInt(stmt, 9, item.imageWidth)
        bindInt(stmt, 10, item.imageHeight)
        bindText(stmt, 11, item.sourceBundleID)
        bindBlob(stmt, 12, item.contentHash)
        sqlite3_bind_int64(stmt, 13, Int64(item.byteCount))
        try step(stmt)
        return db.map { sqlite3_last_insert_rowid($0) } ?? 0
    }

    private func updateItem(_ item: ClipboardItem, id: Int64, seq: Int64) throws {
        // Note: is_pinned and content_hash are intentionally not touched on dedup update.
        let sql = """
        UPDATE clipboard_items SET
            kind = ?, copied_at = ?, sort_seq = ?, plain_text = ?, rich_text_data = ?,
            rich_text_uti = ?, image_path = ?, image_width = ?, image_height = ?,
            source_bundle_id = ?, byte_count = ?
        WHERE id = ?;
        """
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, item.kind.rawValue)
        sqlite3_bind_double(stmt, 2, item.copiedAt.timeIntervalSince1970)
        sqlite3_bind_int64(stmt, 3, seq)
        bindText(stmt, 4, item.plainText)
        bindBlob(stmt, 5, item.richTextData)
        bindText(stmt, 6, item.richTextUTI)
        bindText(stmt, 7, item.imageRelativePath)
        bindInt(stmt, 8, item.imageWidth)
        bindInt(stmt, 9, item.imageHeight)
        bindText(stmt, 10, item.sourceBundleID)
        sqlite3_bind_int64(stmt, 11, Int64(item.byteCount))
        sqlite3_bind_int64(stmt, 12, id)
        try step(stmt)
    }

    private func rowToItem(_ stmt: OpaquePointer) -> ClipboardItem {
        let kind = stringColumn(stmt, 1).flatMap(ClipboardItemKind.init(rawValue:)) ?? .text
        return ClipboardItem(
            id: sqlite3_column_int64(stmt, 0),
            kind: kind,
            copiedAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 2)),
            sortSeq: sqlite3_column_int64(stmt, 3),
            isPinned: sqlite3_column_int(stmt, 4) != 0,
            plainText: stringColumn(stmt, 5),
            richTextData: blobColumn(stmt, 6),
            richTextUTI: stringColumn(stmt, 7),
            imageRelativePath: stringColumn(stmt, 8),
            imageWidth: intColumn(stmt, 9),
            imageHeight: intColumn(stmt, 10),
            sourceBundleID: stringColumn(stmt, 11),
            contentHash: blobColumn(stmt, 12) ?? Data(),
            byteCount: Int(sqlite3_column_int64(stmt, 13))
        )
    }

    // MARK: - Low-level bindings

    private func prepare(_ sql: String) throws -> OpaquePointer {
        guard let db else { throw ClipboardDatabaseError.notOpen }
        var statement: OpaquePointer?
        let status = sqlite3_prepare_v2(db, sql, -1, &statement, nil)
        guard status == SQLITE_OK, let statement else {
            throw ClipboardDatabaseError.prepareFailed(code: status, message: errorMessage())
        }
        return statement
    }

    private func step(_ stmt: OpaquePointer) throws {
        let status = sqlite3_step(stmt)
        guard status == SQLITE_DONE else {
            throw ClipboardDatabaseError.sql(code: status, message: errorMessage())
        }
    }

    private func execute(_ sql: String) throws {
        guard let db else { throw ClipboardDatabaseError.notOpen }
        try execute(on: db, sql)
    }

    private func execute(on handle: OpaquePointer, _ sql: String) throws {
        var rawMessage: UnsafeMutablePointer<CChar>?
        let status = sqlite3_exec(handle, sql, nil, nil, &rawMessage)
        guard status == SQLITE_OK else {
            let message = rawMessage.map { String(cString: $0) } ?? "unknown"
            sqlite3_free(rawMessage)
            throw ClipboardDatabaseError.sql(code: status, message: message)
        }
    }

    /// Runs `body` inside a `BEGIN IMMEDIATE` … `COMMIT` transaction, rolling back on error.
    private func withTransaction(_ body: () throws -> Void) throws {
        try execute("BEGIN IMMEDIATE;")
        do {
            try body()
            try execute("COMMIT;")
        } catch {
            try? execute("ROLLBACK;")
            throw error
        }
    }

    private func errorMessage() -> String {
        guard let db, let cString = sqlite3_errmsg(db) else { return "unknown" }
        return String(cString: cString)
    }

    private func bindText(_ stmt: OpaquePointer, _ index: Int32, _ value: String?) {
        if let value {
            sqlite3_bind_text(stmt, index, value, -1, sqliteTransientDestructor)
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    private func bindBlob(_ stmt: OpaquePointer, _ index: Int32, _ value: Data?) {
        guard let value else {
            sqlite3_bind_null(stmt, index)
            return
        }
        value.withUnsafeBytes { buffer in
            _ = sqlite3_bind_blob(stmt, index, buffer.baseAddress, Int32(value.count), sqliteTransientDestructor)
        }
    }

    /// `SQLITE_TRANSIENT` equivalent, computed inline to avoid a non-`Sendable` global.
    private var sqliteTransientDestructor: sqlite3_destructor_type {
        unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    }

    private func bindInt(_ stmt: OpaquePointer, _ index: Int32, _ value: Int?) {
        if let value {
            sqlite3_bind_int64(stmt, index, Int64(value))
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    private func stringColumn(_ stmt: OpaquePointer, _ index: Int32) -> String? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL,
              let cString = sqlite3_column_text(stmt, index) else { return nil }
        return String(cString: cString)
    }

    private func blobColumn(_ stmt: OpaquePointer, _ index: Int32) -> Data? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL else { return nil }
        let count = Int(sqlite3_column_bytes(stmt, index))
        guard count > 0, let bytes = sqlite3_column_blob(stmt, index) else { return Data() }
        return Data(bytes: bytes, count: count)
    }

    private func intColumn(_ stmt: OpaquePointer, _ index: Int32) -> Int? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL else { return nil }
        return Int(sqlite3_column_int64(stmt, index))
    }

    // MARK: - Filesystem hardening

    private func prepareDirectories() throws {
        let fileManager = FileManager.default
        for directory in [paths.baseDirectory, paths.imagesDirectory, paths.thumbnailsDirectory] {
            try fileManager.createDirectory(
                at: directory,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            try? fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        }
    }

    private func hardenFilePermissions() throws {
        let fileManager = FileManager.default
        for url in paths.databaseFiles where fileManager.fileExists(atPath: url.path) {
            try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        }
    }

    private func excludeFromBackup() {
        let fileManager = FileManager.default
        for url in [paths.baseDirectory, paths.imagesDirectory, paths.thumbnailsDirectory, paths.databaseURL]
        where fileManager.fileExists(atPath: url.path) {
            var mutable = url
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? mutable.setResourceValues(values)
        }
    }
}
