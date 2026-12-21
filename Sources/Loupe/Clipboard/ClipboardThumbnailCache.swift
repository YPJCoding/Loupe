import AppKit
import LoupeCore

/// `@MainActor` thumbnail cache for clipboard image rows.
///
/// Decodes `Thumbnails/<hash>_84x64@2x.png` (falling back to the original
/// `Images/<hash>.png`) **off the main thread** and hands the decoded `NSImage` back on the
/// main actor. Cell reuse mismatches are prevented on two levels:
///
/// 1. requests are keyed by content hash + backing-scale bucket, so a recycled cell never
///    reads another row's cached image, and
/// 2. callers pass the hash they requested into their completion closure and compare it
///    against the row they are currently representing (see `ClipboardResultCell`).
///
/// A monotonically increasing ``generation`` drops completions that belong to a wipe.
@MainActor
public final class ClipboardThumbnailCache {
    /// Point size of the thumbnail slot in a clipboard row (`42 x 32pt`, 4:3).
    public static let thumbnailPointSize = CGSize(width: 42, height: 32)

    private let cache = NSCache<NSString, NSImage>()
    private var inFlight: [String: [(NSImage?) -> Void]] = [:]
    private var generation: UInt64 = 0
    private let paths: ClipboardPaths

    public init(paths: ClipboardPaths) {
        self.paths = paths
        cache.countLimit = 240
        cache.totalCostLimit = 12 * 1024 * 1024
    }

    /// Synchronous cache probe (never touches the disk).
    public func cachedThumbnail(forHash hash: Data, scale: CGFloat) -> NSImage? {
        cache.object(forKey: Self.cacheKey(hash: hash, scale: scale) as NSString)
    }

    /// Loads (or returns from cache) the thumbnail for a content hash.
    ///
    /// The completion is always invoked on the main actor, exactly once per request.
    public func loadThumbnail(
        forHash hash: Data,
        scale: CGFloat,
        completion: @escaping @MainActor (NSImage?) -> Void
    ) {
        let key = Self.cacheKey(hash: hash, scale: scale)
        if let cached = cache.object(forKey: key as NSString) {
            completion(cached)
            return
        }
        if inFlight[key] != nil {
            inFlight[key]?.append(completion)
            return
        }
        inFlight[key] = [completion]

        let safeScale = Self.normalizedScale(scale)
        let pixelWidth = Int((Self.thumbnailPointSize.width * safeScale).rounded(.up))
        let maxPixel = max(pixelWidth, Int((Self.thumbnailPointSize.height * safeScale).rounded(.up)))
        let hex = Self.hexString(hash)
        let candidates = [
            paths.thumbnailsDirectory.appending(path: "\(hex)_84x64@2x.png", directoryHint: .notDirectory),
            paths.imagesDirectory.appending(path: "\(hex).png", directoryHint: .notDirectory)
        ]
        let requestGeneration = generation
        let points = Self.thumbnailPointSize

        Task.detached(priority: .userInitiated) { [weak self] in
            let decoded = Self.decode(candidates: candidates, maxPixel: maxPixel)
            await MainActor.run { [weak self] in
                guard let self else { return }
                let image = decoded.map { NSImage(cgImage: $0, size: points) }
                self.finish(key: key, image: image, pixelSize: maxPixel, requestGeneration: requestGeneration)
            }
        }
    }

    /// Drops every cached thumbnail and invalidates in-flight decodes (used after a wipe).
    public func removeAll() {
        generation &+= 1
        cache.removeAllObjects()
        inFlight.removeAll()
    }

    // MARK: - Internals

    private func finish(key: String, image: NSImage?, pixelSize: Int, requestGeneration: UInt64) {
        guard generation == requestGeneration else { return }
        if let image {
            cache.setObject(image, forKey: key as NSString, cost: pixelSize * pixelSize * 4)
        }
        let callbacks = inFlight.removeValue(forKey: key) ?? []
        for callback in callbacks {
            callback(image)
        }
    }

    private static func normalizedScale(_ scale: CGFloat) -> CGFloat {
        scale.isFinite ? max(1, min(scale, 3)) : 2
    }

    private static func cacheKey(hash: Data, scale: CGFloat) -> String {
        let bucket = Int((normalizedScale(scale) * 100).rounded())
        return "\(hexString(hash))@\(bucket)"
    }

    private static func hexString(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }

    /// Reads the first existing candidate file and downsamples it with ImageIO (never a full
    /// bitmap decode, so a 20 MB PNG never inflates into hundreds of megabytes of pixels).
    private nonisolated static func decode(candidates: [URL], maxPixel: Int) -> CGImage? {
        for url in candidates {
            guard let data = try? Data(contentsOf: url, options: .mappedIfSafe), !data.isEmpty else { continue }
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  CGImageSourceGetCount(source) > 0 else { continue }
            let options: [String: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways as String: true,
                kCGImageSourceCreateThumbnailWithTransform as String: true,
                kCGImageSourceThumbnailMaxPixelSize as String: max(1, maxPixel)
            ]
            if let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
                return thumbnail
            }
        }
        return nil
    }
}
