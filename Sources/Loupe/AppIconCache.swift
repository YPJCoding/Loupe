import AppKit

@MainActor
final class AppIconCache {
    private static let targetPointSize: CGFloat = 32
    private let cache = NSCache<NSString, NSImage>()
    private var inFlight: [String: [((NSImage) -> Void)]] = [:]

    init() {
        cache.countLimit = 120
        cache.totalCostLimit = 8 * 1024 * 1024
    }

    func cachedIcon(forPath path: String) -> NSImage? {
        cache.object(forKey: path as NSString)
    }

    func loadIcon(forPath path: String, scale: CGFloat, completion: @escaping @MainActor (NSImage) -> Void) {
        if let cached = cache.object(forKey: path as NSString) {
            completion(cached)
            return
        }
        if inFlight[path] != nil {
            inFlight[path]?.append(completion)
            return
        }
        inFlight[path] = [completion]
        let safeScale = max(1, min(scale, 3))
        let targetPoints = Self.targetPointSize

        Task.detached(priority: .userInitiated) {
            let raw = NSWorkspace.shared.icon(forFile: path)
            let resized = Self.downsample(raw, pointSize: targetPoints, scale: safeScale)
            let pixelDimension = Int(ceil(targetPoints * safeScale))
            let estimatedCost = pixelDimension * pixelDimension * 4
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.cache.setObject(resized, forKey: path as NSString, cost: estimatedCost)
                let callbacks = self.inFlight.removeValue(forKey: path) ?? []
                for callback in callbacks {
                    callback(resized)
                }
            }
        }
    }

    func removeAll() {
        cache.removeAllObjects()
    }

    private nonisolated static func downsample(_ image: NSImage, pointSize: CGFloat, scale: CGFloat) -> NSImage {
        let pixelSize = Int(ceil(pointSize * scale))
        guard pixelSize > 0,
              let rep = NSBitmapImageRep(
                  bitmapDataPlanes: nil,
                  pixelsWide: pixelSize,
                  pixelsHigh: pixelSize,
                  bitsPerSample: 8,
                  samplesPerPixel: 4,
                  hasAlpha: true,
                  isPlanar: false,
                  colorSpaceName: .deviceRGB,
                  bytesPerRow: 0,
                  bitsPerPixel: 0
              ) else {
            return image
        }
        rep.size = NSSize(width: pointSize, height: pointSize)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        if let context = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.current = context
            context.imageInterpolation = .high
            image.draw(
                in: NSRect(x: 0, y: 0, width: pointSize, height: pointSize),
                from: .zero,
                operation: .copy,
                fraction: 1
            )
        }
        let output = NSImage(size: NSSize(width: pointSize, height: pointSize))
        output.addRepresentation(rep)
        return output
    }
}
