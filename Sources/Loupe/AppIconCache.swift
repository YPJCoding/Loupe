import AppKit
import CoreGraphics

@MainActor
final class AppIconCache {
    private static let targetPointSize: CGFloat = 32
    private let cache = NSCache<NSString, NSImage>()
    private var inFlight: [String: [((NSImage) -> Void)]] = [:]
    private var generation: UInt64 = 0

    init() {
        cache.countLimit = 120
        cache.totalCostLimit = 8 * 1024 * 1024
    }

    func cachedIcon(forPath path: String, scale: CGFloat) -> NSImage? {
        cache.object(forKey: Self.cacheKey(forPath: path, scale: scale) as NSString)
    }

    func loadIcon(forPath path: String, scale: CGFloat, completion: @escaping @MainActor (NSImage) -> Void) {
        let safeScale = Self.normalizedScale(scale)
        let key = Self.cacheKey(forPath: path, scale: safeScale)
        if let cached = cache.object(forKey: key as NSString) {
            completion(cached)
            return
        }
        if inFlight[key] != nil {
            inFlight[key]?.append(completion)
            return
        }
        inFlight[key] = [completion]

        let targetPoints = Self.targetPointSize
        let pixelDimension = Int(ceil(targetPoints * safeScale))
        let estimatedCost = pixelDimension * pixelDimension * 4
        let requestGeneration = generation

        // Fetch icon & CGImage on MainActor to satisfy AppKit thread-safety; downsample with CGContext off-main.
        let rawIcon = NSWorkspace.shared.icon(forFile: path)
        var proposedRect = NSRect(x: 0, y: 0, width: targetPoints, height: targetPoints)
        let sourceCGImage = rawIcon.cgImage(forProposedRect: &proposedRect, context: nil, hints: [
            .ctm: AffineTransform(scale: safeScale)
        ])

        guard let sourceCGImage else {
            finish(key: key, image: rawIcon, cost: estimatedCost, requestGeneration: requestGeneration)
            return
        }

        if sourceCGImage.width == pixelDimension && sourceCGImage.height == pixelDimension {
            let output = NSImage(cgImage: sourceCGImage, size: NSSize(width: targetPoints, height: targetPoints))
            finish(key: key, image: output, cost: estimatedCost, requestGeneration: requestGeneration)
            return
        }

        Task.detached(priority: .userInitiated) { [weak self] in
            let scaledCG = Self.downsample(sourceCGImage, pixelSize: pixelDimension)
            await MainActor.run { [weak self] in
                guard let self else { return }
                let output: NSImage
                if let scaledCG {
                    output = NSImage(cgImage: scaledCG, size: NSSize(width: targetPoints, height: targetPoints))
                } else {
                    output = rawIcon
                }
                self.finish(key: key, image: output, cost: estimatedCost, requestGeneration: requestGeneration)
            }
        }
    }

    func removeAll() {
        generation &+= 1
        cache.removeAllObjects()
        inFlight.removeAll()
    }

    private func finish(key: String, image: NSImage, cost: Int, requestGeneration: UInt64) {
        guard generation == requestGeneration else { return }
        cache.setObject(image, forKey: key as NSString, cost: cost)
        let callbacks = inFlight.removeValue(forKey: key) ?? []
        for callback in callbacks {
            callback(image)
        }
    }

    private static func normalizedScale(_ scale: CGFloat) -> CGFloat {
        scale.isFinite ? max(1, min(scale, 3)) : 2
    }

    private static func cacheKey(forPath path: String, scale: CGFloat) -> String {
        let bucket = Int((normalizedScale(scale) * 100).rounded())
        return "\(path)@\(bucket)"
    }

    private nonisolated static func downsample(_ image: CGImage, pixelSize: Int) -> CGImage? {
        guard pixelSize > 0, image.width > 0, image.height > 0 else { return nil }
        if image.width == pixelSize && image.height == pixelSize {
            return image
        }
        let colorSpace: CGColorSpace
        if let sourceSpace = image.colorSpace, sourceSpace.model == .rgb, sourceSpace.supportsOutput {
            colorSpace = sourceSpace
        } else {
            colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        }
        guard let context = CGContext(
            data: nil,
            width: pixelSize,
            height: pixelSize,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        context.interpolationQuality = .high
        let canvas = CGFloat(pixelSize)
        let aspect = min(canvas / CGFloat(image.width), canvas / CGFloat(image.height))
        let drawWidth = CGFloat(image.width) * aspect
        let drawHeight = CGFloat(image.height) * aspect
        let drawRect = CGRect(
            x: (canvas - drawWidth) / 2,
            y: (canvas - drawHeight) / 2,
            width: drawWidth,
            height: drawHeight
        )
        context.draw(image, in: drawRect)
        return context.makeImage()
    }
}
