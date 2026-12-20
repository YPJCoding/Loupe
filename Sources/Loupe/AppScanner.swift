import Foundation
import LoupeCore

@MainActor
final class AppScanner {
    var onUpdate: (([AppEntry]) -> Void)?
    private(set) var indexedAppCount = 0

    private let preferences: AppPreferences
    private var requestedRoots: [String] = []
    private var index: [String: AppIndexRoot] = [:]
    private var activeTask: Task<Void, Never>?
    private var generation: UInt64 = 0

    init(preferences: AppPreferences) {
        self.preferences = preferences
    }

    isolated deinit {
        activeTask?.cancel()
    }

    func refresh(force: Bool = false) {
        let roots = preferences.scanDirectories.compactMap(ScanDirectory.normalizeValidated)
        let rootsChanged = roots != requestedRoots
        let validSet = Set(roots)
        let removedCachedRoot = index.keys.contains { !validSet.contains($0) }
        requestedRoots = roots

        if removedCachedRoot {
            index = index.filter { validSet.contains($0.key) }
            publishEntries(pruneLaunchCounts: false)
        }

        if activeTask != nil {
            guard force || rootsChanged else { return }
            activeTask?.cancel()
            activeTask = nil
        }

        generation &+= 1
        let currentGeneration = generation
        let previousSnapshot = index
        let excludedBundleIDs: Set<String> = Bundle.main.bundleIdentifier.map { [$0] } ?? []
        let mainBundleURL = Bundle.main.bundleURL
        let excludedBundleURLs: Set<URL> = mainBundleURL.pathExtension.lowercased() == "app" ? [mainBundleURL] : []

        activeTask = Task.detached(priority: .utility) { [weak self] in
            var updated = previousSnapshot
            var changed = false

            await withTaskGroup(of: (String, AppIndexRoot, Bool).self) { group in
                for root in roots {
                    let old = previousSnapshot[root]
                    group.addTask {
                        let result = AppDirectoryScanner.refreshRoot(
                            root,
                            previous: old,
                            force: force,
                            excludedBundleIDs: excludedBundleIDs,
                            excludedBundleURLs: excludedBundleURLs
                        )
                        return (root, result.index, result.changed)
                    }
                }
                for await (root, rootIndex, didChange) in group {
                    if Task.isCancelled { break }
                    updated[root] = rootIndex
                    if didChange { changed = true }
                }
            }

            guard !Task.isCancelled else { return }
            let finalIndex = updated
            let didChange = changed
            let allRootsHealthy = !roots.isEmpty && roots.allSatisfy { finalIndex[$0]?.hadReadError == false }

            await MainActor.run { [weak self] in
                guard let self, self.generation == currentGeneration else { return }
                self.activeTask = nil
                if didChange || rootsChanged {
                    self.index = finalIndex
                    self.publishEntries(pruneLaunchCounts: allRootsHealthy)
                }
            }
        }
    }

    private func publishEntries(pruneLaunchCounts: Bool) {
        let merged = AppDirectoryScanner.mergedEntries(roots: requestedRoots, index: index)
        indexedAppCount = merged.count
        if pruneLaunchCounts {
            preferences.pruneLaunchCounts(keeping: Set(merged.map(\.path)))
        }
        onUpdate?(merged)
    }
}
