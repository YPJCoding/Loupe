import Foundation

public struct AppIndexRoot: Sendable {
    private(set) var directoryStamps: [String: Date?] = [:]
    private(set) var infoPlistStamps: [String: Date?] = [:]
    private(set) var canonicalKeys: [String: String] = [:]
    private(set) var preferredLanguages: [String] = Locale.preferredLanguages
    private(set) var excludedBundleIDs: Set<String> = []
    private(set) var excludedCanonicalKeys: Set<String> = []
    public private(set) var hadReadError = false
    public private(set) var entries: [String: AppEntry] = [:]

    public init() {}

    func isUpToDate(
        excludedBundleIDs: Set<String> = [],
        excludedCanonicalKeys: Set<String> = []
    ) -> Bool {
        guard !hadReadError,
              preferredLanguages == Locale.preferredLanguages,
              self.excludedBundleIDs == excludedBundleIDs,
              self.excludedCanonicalKeys == excludedCanonicalKeys else { return false }
        guard directoryStamps.allSatisfy({
            guard let expected = $0.value, let current = Self.modifiedDate(atPath: $0.key) else { return false }
            return current == expected
        }) else { return false }
        return infoPlistStamps.allSatisfy {
            guard let expected = $0.value, let current = Self.modifiedDate(atPath: $0.key) else { return false }
            return current == expected
        }
    }

    mutating func scan(
        rootPath: String,
        maxDepth: Int = 2,
        previous: [String: AppEntry] = [:],
        excludedBundleIDs: Set<String> = [],
        excludedCanonicalKeys: Set<String> = []
    ) {
        self.excludedBundleIDs = excludedBundleIDs
        self.excludedCanonicalKeys = excludedCanonicalKeys
        var visitedDirectories: Set<String> = []
        var seenCanonicalApps: Set<String> = []
        let rootURL = URL(filePath: rootPath, directoryHint: .isDirectory)
        let rootCaseSensitive = ScanDirectory.volumeIsCaseSensitive(for: rootURL)
        scanDirectory(
            rootURL,
            remainingDepth: maxDepth,
            rootCaseSensitive: rootCaseSensitive,
            previous: previous,
            visitedDirectories: &visitedDirectories,
            seenCanonicalApps: &seenCanonicalApps
        )
    }

    private mutating func scanDirectory(
        _ directory: URL,
        remainingDepth: Int,
        rootCaseSensitive: Bool,
        previous: [String: AppEntry],
        visitedDirectories: inout Set<String>,
        seenCanonicalApps: inout Set<String>
    ) {
        guard !Task.isCancelled else {
            hadReadError = true
            return
        }

        // Never descend inside an `.app` bundle (prevents indexing nested helper apps if user adds an .app root).
        if directory.pathExtension.lowercased() == "app" {
            return
        }

        let canonical = directory.resolvingSymlinksInPath().standardizedFileURL
        let visitKey = ScanDirectory.equivalenceKey(
            forResolvedPath: canonical.path,
            caseSensitive: rootCaseSensitive
        )
        guard visitedDirectories.insert(visitKey).inserted else { return }

        let manager = FileManager.default
        let children: [URL]
        do {
            children = try manager.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                options: .skipsHiddenFiles
            )
        } catch {
            // Do not cache directory stamps on read/permission failure (e.g., before TCC approval).
            hadReadError = true
            return
        }

        directoryStamps[directory.path] = Self.modifiedDate(atPath: directory.path)
        if canonical.path != directory.path {
            directoryStamps[canonical.path] = Self.modifiedDate(atPath: canonical.path)
        }

        for child in children {
            if Task.isCancelled {
                hadReadError = true
                return
            }

            let properties = try? child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            let isSymlink = properties?.isSymbolicLink == true
            // Fast path: skip ordinary non-symlink files without calling `resolvingSymlinksInPath()`.
            if !isSymlink, properties?.isDirectory != true {
                continue
            }

            let target: URL
            let isDirectory: Bool
            if isSymlink {
                target = child.resolvingSymlinksInPath().standardizedFileURL
                isDirectory = (try? target.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            } else {
                target = child.standardizedFileURL
                isDirectory = true
            }
            guard isDirectory else { continue }

            let isAppExtension = child.pathExtension.lowercased() == "app" || target.pathExtension.lowercased() == "app"
            if isAppExtension {
                let infoPlistPath = target.appending(path: "Contents/Info.plist").path
                let hasInfoPlist = manager.fileExists(atPath: infoPlistPath)
                let isWrapped = !hasInfoPlist && manager.fileExists(atPath: target.appending(path: "WrappedBundle").path)
                guard hasInfoPlist || isWrapped else { continue }

                let targetCaseSensitive = isSymlink
                    ? ScanDirectory.volumeIsCaseSensitive(for: target)
                    : rootCaseSensitive
                let canonicalAppKey = ScanDirectory.equivalenceKey(
                    forResolvedPath: target.path,
                    caseSensitive: targetCaseSensitive
                )
                guard seenCanonicalApps.insert(canonicalAppKey).inserted else { continue }

                if isSymlink {
                    let targetParent = target.deletingLastPathComponent().path
                    if directoryStamps[targetParent] == nil {
                        directoryStamps[targetParent] = Self.modifiedDate(atPath: targetParent)
                    }
                }

                // Track Info.plist (or bundle dir for wrapped apps) so in-place app updates invalidate cache.
                let stampPath = hasInfoPlist ? infoPlistPath : target.path
                infoPlistStamps[stampPath] = Self.modifiedDate(atPath: stampPath)

                if excludedCanonicalKeys.contains(canonicalAppKey) {
                    continue
                }
                if !excludedBundleIDs.isEmpty,
                   hasInfoPlist,
                   let bundleID = Self.bundleIdentifier(atInfoPlistPath: infoPlistPath),
                   excludedBundleIDs.contains(bundleID) {
                    continue
                }

                // Keep symlink entry URL stable across versioned symlink targets (e.g. Homebrew Cask).
                let entryURL = (isSymlink && child.pathExtension.lowercased() == "app")
                    ? child.standardizedFileURL
                    : target
                let fileName = entryURL.deletingPathExtension().lastPathComponent
                let localized = (try? target.resourceValues(forKeys: [.localizedNameKey]).localizedName)
                    ?? manager.displayName(atPath: target.path)
                let displayName = localized.lowercased().hasSuffix(".app")
                    ? String(localized.dropLast(4))
                    : localized

                let entryKey = entryURL.path
                canonicalKeys[entryKey] = canonicalAppKey
                if let cached = previous[entryKey],
                   cached.fileName == fileName,
                   cached.displayName == displayName {
                    entries[entryKey] = cached
                } else {
                    entries[entryKey] = AppEntry(url: entryURL, displayName: displayName, fileName: fileName)
                }
            } else if remainingDepth > 1 {
                let childCaseSensitive = isSymlink
                    ? ScanDirectory.volumeIsCaseSensitive(for: target)
                    : rootCaseSensitive
                scanDirectory(
                    child,
                    remainingDepth: remainingDepth - 1,
                    rootCaseSensitive: childCaseSensitive,
                    previous: previous,
                    visitedDirectories: &visitedDirectories,
                    seenCanonicalApps: &seenCanonicalApps
                )
            }
        }
    }

    private static func modifiedDate(atPath path: String) -> Date? {
        try? URL(filePath: path).resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }

    private static func bundleIdentifier(atInfoPlistPath path: String) -> String? {
        guard let dict = NSDictionary(contentsOfFile: path) else { return nil }
        return dict["CFBundleIdentifier"] as? String
    }

    static func canonicalKeys(forBundleURLs urls: Set<URL>) -> Set<String> {
        var keys: Set<String> = []
        for url in urls {
            let resolved = url.resolvingSymlinksInPath().standardizedFileURL
            let caseSensitive = ScanDirectory.volumeIsCaseSensitive(for: resolved)
            keys.insert(ScanDirectory.equivalenceKey(forResolvedPath: resolved.path, caseSensitive: caseSensitive))
        }
        return keys
    }
}

public enum AppDirectoryScanner {
    public static func refreshRoot(
        _ rootPath: String,
        previous: AppIndexRoot?,
        force: Bool,
        excludedBundleIDs: Set<String> = [],
        excludedBundleURLs: Set<URL> = []
    ) -> (index: AppIndexRoot, changed: Bool) {
        let excludedCanonicalKeys = AppIndexRoot.canonicalKeys(forBundleURLs: excludedBundleURLs)
        if !force,
           let previous,
           previous.isUpToDate(
               excludedBundleIDs: excludedBundleIDs,
               excludedCanonicalKeys: excludedCanonicalKeys
           ) {
            return (previous, false)
        }
        var fresh = AppIndexRoot()
        fresh.scan(
            rootPath: rootPath,
            maxDepth: 2,
            previous: previous?.entries ?? [:],
            excludedBundleIDs: excludedBundleIDs,
            excludedCanonicalKeys: excludedCanonicalKeys
        )
        return (fresh, true)
    }

    /// Pure in-memory merge using precomputed canonical keys (zero filesystem I/O on MainActor).
    public static func mergedEntries(
        roots: [String],
        index: [String: AppIndexRoot]
    ) -> [AppEntry] {
        var entriesByKey: [String: AppEntry] = [:]
        var seenCanonical: Set<String> = []
        for root in roots {
            guard let rootIndex = index[root] else { continue }
            for path in rootIndex.entries.keys.sorted() {
                guard let entry = rootIndex.entries[path] else { continue }
                let canonicalKey = rootIndex.canonicalKeys[path] ?? path
                if seenCanonical.insert(canonicalKey).inserted {
                    entriesByKey[path] = entry
                }
            }
        }
        return entriesByKey.values.sorted { lhs, rhs in
            if lhs.path != rhs.path { return lhs.path < rhs.path }
            return lhs.displayName < rhs.displayName
        }
    }
}
