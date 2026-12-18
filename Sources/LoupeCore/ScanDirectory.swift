import Foundation

public enum ScanDirectory {
    public static let defaults = ["/Applications", "/System/Applications", "~/Applications"]

    /// Validates and normalizes an absolute or tilde-prefixed directory path.
    /// Rejects empty, whitespace-only, or relative paths so they can never resolve to CWD (`/`).
    public static func normalizeValidated(_ path: String) -> String? {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard trimmed.hasPrefix("/") || trimmed == "~" || trimmed.hasPrefix("~/") else { return nil }
        let expanded = (trimmed as NSString).expandingTildeInPath
        guard expanded.hasPrefix("/") else { return nil }
        return URL(filePath: expanded, directoryHint: .isDirectory).standardizedFileURL.path
    }

    public static func normalize(_ path: String) -> String {
        normalizeValidated(path) ?? ""
    }

    public static func deduplicate(_ paths: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for path in paths {
            guard let normalized = normalizeValidated(path) else { continue }
            let key = equivalenceKey(forNormalizedPath: normalized)
            if seen.insert(key).inserted {
                result.append(path)
            }
        }
        return result
    }

    public static func adding(_ path: String, to paths: [String]) -> [String] {
        guard let normalized = normalizeValidated(path) else { return deduplicate(paths) }
        return deduplicate(paths + [normalized])
    }

    public static func removing(_ path: String, from paths: [String]) -> [String] {
        guard let normalized = normalizeValidated(path) else { return deduplicate(paths) }
        let targetKey = equivalenceKey(forNormalizedPath: normalized)
        return deduplicate(paths).filter { existing in
            guard let existingNormalized = normalizeValidated(existing) else { return false }
            return equivalenceKey(forNormalizedPath: existingNormalized) != targetKey
        }
    }

    public static func restoringDefaults() -> [String] { defaults }

    static func volumeIsCaseSensitive(for url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey])
            .volumeSupportsCaseSensitiveNames) ?? false
    }

    static func equivalenceKey(forResolvedPath resolvedPath: String, caseSensitive: Bool) -> String {
        caseSensitive ? resolvedPath : resolvedPath.lowercased()
    }

    /// Resolves symlinks and folds case on case-insensitive volumes (default APFS) for deduplication.
    static func equivalenceKey(forNormalizedPath normalized: String) -> String {
        let url = URL(filePath: normalized, directoryHint: .isDirectory)
        let resolved = url.resolvingSymlinksInPath().standardizedFileURL
        return equivalenceKey(forResolvedPath: resolved.path, caseSensitive: volumeIsCaseSensitive(for: resolved))
    }
}
