import Foundation
import LoupeClipboard
import LoupeCore
import Testing

struct ClipboardDatabaseTests {
    private func makeTempDir() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appending(path: "loupe-clipboard-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func textItem(_ text: String, copiedAt: Date = Date(timeIntervalSince1970: 100)) -> ClipboardItem {
        let snapshot = ClipboardSnapshot(
            entries: [.init(type: ClipboardSnapshot.plainTextType, data: Data(text.utf8))],
            plainText: text
        )
        let capture = ClipboardPolicy.capture(from: snapshot)!
        return capture.draftItem(copiedAt: copiedAt, sourceBundleID: "com.example.app", imageRelativePath: nil)
    }

    @Test func readsAndWritesTextItems() async throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let db = ClipboardDatabase(baseDirectory: dir)

        _ = try await db.insertOrUpdate(textItem("alpha", copiedAt: Date(timeIntervalSince1970: 1)))
        _ = try await db.insertOrUpdate(textItem("beta", copiedAt: Date(timeIntervalSince1970: 2)))

        let items = try await db.loadItems()
        #expect(items.count == 2)
        #expect(items.map(\.plainText) == ["beta", "alpha"]) // newest first
        #expect(items.allSatisfy { $0.kind == .text })
        #expect(items.allSatisfy { $0.sourceBundleID == "com.example.app" })
        await db.close()
    }

    @Test func dedupUpdatesTimePreservesPinAndIncrementsSequence() async throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let db = ClipboardDatabase(baseDirectory: dir)

        let inserted = try await db.insertOrUpdate(textItem("dup", copiedAt: Date(timeIntervalSince1970: 1)))
        try await db.setPinned(id: inserted.id, isPinned: true)

        let updated = try await db.insertOrUpdate(textItem("dup", copiedAt: Date(timeIntervalSince1970: 5)))
        #expect(updated.id == inserted.id)
        #expect(updated.isPinned == true) // pin preserved across dedup
        #expect(updated.copiedAt == Date(timeIntervalSince1970: 5))
        #expect(updated.sortSeq > inserted.sortSeq)

        let items = try await db.loadItems()
        #expect(items.count == 1) // no duplicate row
        await db.close()
    }

    @Test func pinToggleKeepsTimestamp() async throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let db = ClipboardDatabase(baseDirectory: dir)

        let timestamp = Date(timeIntervalSince1970: 3)
        let inserted = try await db.insertOrUpdate(textItem("pinnable", copiedAt: timestamp))
        try await db.setPinned(id: inserted.id, isPinned: true)

        let loaded = try await db.loadItems().first
        #expect(loaded?.isPinned == true)
        #expect(loaded?.copiedAt == timestamp)
        await db.close()
    }

    @Test func pruneEvictsOldestNonPinnedOnly() async throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let db = ClipboardDatabase(baseDirectory: dir)

        var ids: [Int64] = []
        for index in 0..<5 {
            let inserted = try await db.insertOrUpdate(
                textItem("item-\(index)", copiedAt: Date(timeIntervalSince1970: Double(index)))
            )
            ids.append(inserted.id)
        }
        // Pin the two oldest; the newest non-pinned should survive, older ones evicted.
        try await db.setPinned(id: ids[0], isPinned: true)
        try await db.setPinned(id: ids[1], isPinned: true)

        try await db.prune(limit: 3)

        let items = try await db.loadItems()
        #expect(items.count == 3)
        #expect(items.contains { $0.id == ids[0] })
        #expect(items.contains { $0.id == ids[1] })
        #expect(items.contains { $0.id == ids[4] })
        #expect(!items.contains { $0.id == ids[2] })
        #expect(!items.contains { $0.id == ids[3] })
        await db.close()
    }

    @Test func databaseFilePermissionsAre0600() async throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let db = ClipboardDatabase(baseDirectory: dir)
        _ = try await db.insertOrUpdate(textItem("perms", copiedAt: Date(timeIntervalSince1970: 1)))

        let dbFile = dir.appending(path: "clipboard.sqlite")
        #expect(FileManager.default.fileExists(atPath: dbFile.path))
        let attributes = try FileManager.default.attributesOfItem(atPath: dbFile.path)
        let permissions = try #require(attributes[.posixPermissions] as? NSNumber)
        #expect((permissions.intValue & 0o777) == 0o600)
        await db.close()
    }

    @Test func deleteAllRemovesDatabaseWALAndImageFiles() async throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let db = ClipboardDatabase(baseDirectory: dir)

        _ = try await db.insertOrUpdate(textItem("hello", copiedAt: Date(timeIntervalSince1970: 1)))

        // Drop a physical image file + image row (as the image store would).
        let imagesDir = dir.appending(path: "Images", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: imagesDir, withIntermediateDirectories: true)
        let imageFile = imagesDir.appending(path: "abc.png")
        try Data("fake-png".utf8).write(to: imageFile)
        let imageItem = ClipboardItem(
            kind: .image,
            copiedAt: Date(timeIntervalSince1970: 2),
            imageRelativePath: "Images/abc.png",
            contentHash: ClipboardPolicy.contentHash(prefix: "image", data: Data("fake-png".utf8))
        )
        _ = try await db.insertOrUpdate(imageItem)

        let dbFile = dir.appending(path: "clipboard.sqlite")
        let walFile = URL(filePath: dbFile.path + "-wal")
        let shmFile = URL(filePath: dbFile.path + "-shm")
        #expect(FileManager.default.fileExists(atPath: dbFile.path))
        #expect(FileManager.default.fileExists(atPath: walFile.path))
        #expect(FileManager.default.fileExists(atPath: imageFile.path))

        try await db.deleteAll()

        #expect(!FileManager.default.fileExists(atPath: dbFile.path))
        #expect(!FileManager.default.fileExists(atPath: walFile.path))
        #expect(!FileManager.default.fileExists(atPath: shmFile.path))
        #expect(!FileManager.default.fileExists(atPath: imagesDir.path))
        #expect(!FileManager.default.fileExists(atPath: dir.appending(path: "Thumbnails").path))
    }

    @Test func touchMovesUnpinnedItemToTopAndPreservesFields() async throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let db = ClipboardDatabase(baseDirectory: dir)

        let richData = Data("{\\rtf1 rich}".utf8)
        let richItem = ClipboardItem(
            kind: .text,
            copiedAt: Date(timeIntervalSince1970: 1),
            isPinned: false,
            plainText: "older-rich",
            richTextData: richData,
            richTextUTI: "public.rtf",
            sourceBundleID: "com.example.editor",
            contentHash: ClipboardPolicy.contentHash(prefix: "text", data: Data("older-rich".utf8)),
            byteCount: 10
        )
        let olderRich = try await db.insertOrUpdate(richItem)

        let imageItem = ClipboardItem(
            kind: .image,
            copiedAt: Date(timeIntervalSince1970: 2),
            isPinned: false,
            imageRelativePath: "Images/sample.png",
            imageWidth: 100,
            imageHeight: 80,
            sourceBundleID: "com.example.preview",
            contentHash: ClipboardPolicy.contentHash(prefix: "image", data: Data("sample-png".utf8)),
            byteCount: 10
        )
        let olderImage = try await db.insertOrUpdate(imageItem)
        _ = try await db.insertOrUpdate(textItem("newest", copiedAt: Date(timeIntervalSince1970: 3)))

        let touchDate1 = Date(timeIntervalSince1970: 10)
        try await db.touch(id: olderRich.id, at: touchDate1)

        var items = try await db.loadItems()
        #expect(items.map(\.id).first == olderRich.id)
        let reloadedRich = try #require(items.first)
        #expect(reloadedRich.copiedAt == touchDate1)
        #expect(reloadedRich.sortSeq > olderRich.sortSeq)
        #expect(reloadedRich.isPinned == false)
        #expect(reloadedRich.richTextData == richData)
        #expect(reloadedRich.richTextUTI == "public.rtf")
        #expect(reloadedRich.sourceBundleID == "com.example.editor")

        let touchDate2 = Date(timeIntervalSince1970: 20)
        try await db.touch(id: olderImage.id, at: touchDate2)

        items = try await db.loadItems()
        #expect(items.map(\.id).first == olderImage.id)
        let reloadedImage = try #require(items.first)
        #expect(reloadedImage.copiedAt == touchDate2)
        #expect(reloadedImage.sortSeq > reloadedRich.sortSeq)
        #expect(reloadedImage.isPinned == false)
        #expect(reloadedImage.imageRelativePath == "Images/sample.png")
        #expect(reloadedImage.imageWidth == 100)
        #expect(reloadedImage.imageHeight == 80)

        await db.close()
    }

    @Test func touchMovesPinnedItemToTopOfPinnedSection() async throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let db = ClipboardDatabase(baseDirectory: dir)

        let pinnedOlder = try await db.insertOrUpdate(textItem("pinned-older", copiedAt: Date(timeIntervalSince1970: 1)))
        let pinnedNewer = try await db.insertOrUpdate(textItem("pinned-newer", copiedAt: Date(timeIntervalSince1970: 2)))
        let unpinned = try await db.insertOrUpdate(textItem("unpinned", copiedAt: Date(timeIntervalSince1970: 3)))
        try await db.setPinned(id: pinnedOlder.id, isPinned: true)
        try await db.setPinned(id: pinnedNewer.id, isPinned: true)

        let touchDate = Date(timeIntervalSince1970: 10)
        try await db.touch(id: pinnedOlder.id, at: touchDate)

        let items = try await db.loadItems()
        #expect(items.map(\.id) == [pinnedOlder.id, pinnedNewer.id, unpinned.id])
        #expect(items[0].isPinned == true)
        #expect(items[0].copiedAt == touchDate)
        #expect(items[0].sortSeq > pinnedNewer.sortSeq)

        await db.close()
    }

    @Test func touchMissingIDIsNoOp() async throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let db = ClipboardDatabase(baseDirectory: dir)

        let existing = try await db.insertOrUpdate(textItem("keep", copiedAt: Date(timeIntervalSince1970: 1)))
        try await db.touch(id: 999_999, at: Date(timeIntervalSince1970: 50))

        let items = try await db.loadItems()
        #expect(items.count == 1)
        #expect(items[0].id == existing.id)
        #expect(items[0].copiedAt == existing.copiedAt)
        #expect(items[0].sortSeq == existing.sortSeq)

        await db.close()
    }

    @Test func touchAfterDeleteAllDoesNotRecreateDatabase() async throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let db = ClipboardDatabase(baseDirectory: dir)

        let existing = try await db.insertOrUpdate(textItem("wipe-me", copiedAt: Date(timeIntervalSince1970: 1)))
        try await db.deleteAll()

        let dbFile = dir.appending(path: "clipboard.sqlite")
        #expect(!FileManager.default.fileExists(atPath: dbFile.path))

        try await db.touch(id: existing.id, at: Date(timeIntervalSince1970: 10))
        #expect(!FileManager.default.fileExists(atPath: dbFile.path))

        await db.close()
    }
}
