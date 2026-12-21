import Foundation

/// Canonical on-disk layout for clipboard data:
/// `~/Library/Application Support/<bundle-id>/Clipboard/`
///   ├─ `clipboard.sqlite` (+ `-wal` / `-shm`)
///   ├─ `Images/<hash>.png`
///   └─ `Thumbnails/<hash>_84x64@2x.png`
public struct ClipboardPaths: Sendable {
    public let baseDirectory: URL

    public init(baseDirectory: URL) {
        self.baseDirectory = baseDirectory
    }

    public var databaseURL: URL {
        baseDirectory.appending(path: "clipboard.sqlite", directoryHint: .notDirectory)
    }

    public var journalURL: URL {
        URL(filePath: databaseURL.path + "-wal")
    }

    public var sharedMemoryURL: URL {
        URL(filePath: databaseURL.path + "-shm")
    }

    public var imagesDirectory: URL {
        baseDirectory.appending(path: "Images", directoryHint: .isDirectory)
    }

    public var thumbnailsDirectory: URL {
        baseDirectory.appending(path: "Thumbnails", directoryHint: .isDirectory)
    }

    /// The SQLite files that must all be removed on a full wipe.
    public var databaseFiles: [URL] {
        [databaseURL, journalURL, sharedMemoryURL]
    }

    /// Resolves a stored relative image path against the base directory.
    public func resolve(_ relativePath: String) -> URL {
        baseDirectory.appending(path: relativePath, directoryHint: .notDirectory)
    }

    /// `~/Library/Application Support/<bundle-id>/Clipboard/`.
    public static func defaultBaseDirectory() -> URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
                .appending(path: "Library/Application Support", directoryHint: .isDirectory)
        let bundleID = Bundle.main.bundleIdentifier ?? "io.github.ypjcoding.loupe"
        return support
            .appending(path: bundleID, directoryHint: .isDirectory)
            .appending(path: "Clipboard", directoryHint: .isDirectory)
    }
}
