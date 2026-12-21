import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Background image store: writes normalized PNGs and generates thumbnails.
///
/// Runs off the main actor. All files are `0600`, directories `0700`, and every path is
/// excluded from Time Machine backups. Also provides orphan-file cleanup so images that
/// no longer have a database row can be reclaimed.
public actor ClipboardImageStore {
    private let paths: ClipboardPaths

    public init(paths: ClipboardPaths) {
        self.paths = paths
    }

    public init(baseDirectory: URL) {
        self.paths = ClipboardPaths(baseDirectory: baseDirectory)
    }

    public var baseDirectory: URL { paths.baseDirectory }

    /// Writes normalized PNG bytes to `Images/<hash>.png` and returns the relative path.
    @discardableResult
    public func store(pngData: Data, contentHash: Data) throws -> String {
        try prepareDirectories()
        let fileName = Self.hexString(contentHash) + ".png"
        let url = paths.imagesDirectory.appending(path: fileName, directoryHint: .notDirectory)
        try writeFile(pngData, to: url)
        return "Images/" + fileName
    }

    /// Generates a `84x64@2x` (max 168px) thumbnail into `Thumbnails/`.
    /// Returns the relative path, or `nil` if the source is not decodable.
    @discardableResult
    public func generateThumbnail(pngData: Data, contentHash: Data) throws -> String? {
        try prepareDirectories()
        guard let source = CGImageSourceCreateWithData(pngData as CFData, nil) else { return nil }
        let options: [String: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways as String: true,
            kCGImageSourceCreateThumbnailWithTransform as String: true,
            kCGImageSourceThumbnailMaxPixelSize as String: 168
        ]
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let flattened = Self.flattenToRGBA(thumbnail) else {
            return nil
        }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            output as CFMutableData, UTType.png.identifier as CFString, 1, nil
        ) else {
            return nil
        }
        CGImageDestinationAddImage(destination, flattened, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        let fileName = Self.hexString(contentHash) + "_84x64@2x.png"
        let url = paths.thumbnailsDirectory.appending(path: fileName, directoryHint: .notDirectory)
        try writeFile(output as Data, to: url)
        return "Thumbnails/" + fileName
    }

    /// Resolves a stored relative path to an absolute URL.
    public func resolve(_ relativePath: String) -> URL {
        paths.resolve(relativePath)
    }

    /// Deletes image/thumbnail files that are not part of `retainedRelativePaths`.
    /// Passing an empty set removes every stored image and thumbnail.
    public func cleanupOrphans(retainingRelativePaths: Set<String>) {
        removeUnreferenced(in: paths.imagesDirectory, prefix: "Images", retaining: retainingRelativePaths)
        removeUnreferenced(in: paths.thumbnailsDirectory, prefix: "Thumbnails", retaining: retainingRelativePaths)
    }

    /// Deletes specific stored files by relative path (used to roll back a capture whose
    /// generation became stale right after writing, so no orphan files remain).
    public func remove(relativePaths: [String]) {
        let fileManager = FileManager.default
        for relativePath in relativePaths {
            try? fileManager.removeItem(at: paths.resolve(relativePath))
        }
    }

    // MARK: - Internals

    private func removeUnreferenced(in directory: URL, prefix: String, retaining retained: Set<String>) {
        let fileManager = FileManager.default
        guard let contents = try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else {
            return
        }
        for file in contents {
            let relative = prefix + "/" + file.lastPathComponent
            if !retained.contains(relative) {
                try? fileManager.removeItem(at: file)
            }
        }
    }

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

    private func writeFile(_ data: Data, to url: URL) throws {
        let fileManager = FileManager.default
        try data.write(to: url, options: .atomic)
        try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        var mutable = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? mutable.setResourceValues(values)
    }

    /// Redraws `image` into a standard 8-bit premultiplied-RGBA bitmap so the ImageIO PNG
    /// encoder can always finalize it (grayscale+alpha / CMYK sources otherwise fail).
    static func flattenToRGBA(_ image: CGImage) -> CGImage? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0,
              let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return nil
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    static func hexString(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }
}
