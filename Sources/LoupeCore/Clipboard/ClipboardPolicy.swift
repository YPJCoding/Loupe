import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The result of classifying a pasteboard snapshot into a storable record.
///
/// Carries the normalized payload, its kind-prefixed SHA-256 digest, and byte count.
/// Use ``draftItem(copiedAt:sourceBundleID:imageRelativePath:)`` to turn it into a
/// persistable ``ClipboardItem`` (the image path is supplied by the image store once
/// the PNG has been written to disk).
public enum ClipboardCapture: Equatable, Sendable {
    case text(ClipboardTextPayload, contentHash: Data, byteCount: Int)
    case image(ClipboardImagePayload, contentHash: Data, byteCount: Int)

    public var kind: ClipboardItemKind {
        switch self {
        case .text: .text
        case .image: .image
        }
    }

    public var contentHash: Data {
        switch self {
        case let .text(_, hash, _): hash
        case let .image(_, hash, _): hash
        }
    }

    public var byteCount: Int {
        switch self {
        case let .text(_, _, count): count
        case let .image(_, _, count): count
        }
    }

    /// Builds a draft ``ClipboardItem`` (id / sortSeq assigned later by the repository).
    public func draftItem(copiedAt: Date, sourceBundleID: String?, imageRelativePath: String?) -> ClipboardItem {
        switch self {
        case let .text(payload, hash, byteCount):
            return ClipboardItem(
                kind: .text,
                copiedAt: copiedAt,
                plainText: payload.plainText,
                richTextData: payload.richTextData,
                richTextUTI: payload.richTextUTI,
                sourceBundleID: sourceBundleID,
                contentHash: hash,
                byteCount: byteCount
            )
        case let .image(payload, hash, byteCount):
            return ClipboardItem(
                kind: .image,
                copiedAt: copiedAt,
                imageRelativePath: imageRelativePath,
                imageWidth: payload.pixelWidth,
                imageHeight: payload.pixelHeight,
                sourceBundleID: sourceBundleID,
                contentHash: hash,
                byteCount: byteCount
            )
        }
    }
}

/// Pure clipboard capture policy: filtering, classification, size limits, dedup hashing,
/// the unique ordering rule, and capacity trimming.
///
/// Framework-free (no AppKit). Image handling uses `ImageIO`/`CoreGraphics` only to
/// normalize to PNG and read pixel dimensions — still a deterministic, side-effect-free
/// transformation (nothing is written to disk here).
public enum ClipboardPolicy {
    /// Hard size ceilings (bytes).
    public static let plainTextByteLimit = 2 * 1024 * 1024
    public static let richTextByteLimit = 4 * 1024 * 1024
    public static let imageByteLimit = 20 * 1024 * 1024

    /// Image decompression-bomb guards (checked *before* decoding pixels).
    public static let maxImagePixelDimension = 8192
    public static let maxImagePixelCount = 16_777_216 // 16 MP

    /// Fixed number of retained history records (pinned items are exempt from auto-eviction).
    public static let maxHistoryCount = 200

    // MARK: - Capture

    /// Classifies a snapshot, applying the strict filter order:
    /// 1. file references (highest priority exclusion)
    /// 2. privacy / sensitive / remote markers
    /// 3. image vs text
    ///
    /// When a snapshot carries **both** an image and meaningful plain text (e.g. copying
    /// cells from Numbers / Excel / Word, which put an image preview alongside the text),
    /// text wins so tabular copies are not recorded as screenshots. The image is only
    /// preferred when there is no valid text at all, or the only text is a single URL
    /// (e.g. a browser's auxiliary URL string next to a copied image).
    ///
    /// Returns `nil` when the snapshot should not be recorded.
    public static func capture(from snapshot: ClipboardSnapshot) -> ClipboardCapture? {
        if snapshot.hasFileReference { return nil }
        if snapshot.hasPrivacyMarker { return nil }

        let text = textCapture(from: snapshot)
        let prefersImage: Bool
        if text == nil {
            prefersImage = true
        } else if let raw = snapshot.effectivePlainText {
            prefersImage = isSingleURLOnly(raw)
        } else {
            prefersImage = false
        }

        if prefersImage, let image = imageCapture(from: snapshot) {
            return image
        }
        return text
    }

    /// `true` when `text` is exactly one `http`/`https` URL token (no whitespace).
    static func isSingleURLOnly(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(where: \.isWhitespace) else { return false }
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else {
            return false
        }
        return true
    }

    // MARK: - Text

    static func textCapture(from snapshot: ClipboardSnapshot) -> ClipboardCapture? {
        guard let raw = snapshot.effectivePlainText else { return nil }
        let normalized = normalizeText(raw)
        guard !normalized.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let plainByteCount = normalized.utf8.count
        guard plainByteCount <= plainTextByteLimit else { return nil }

        var richData: Data?
        var richUTI: String?
        if let rich = richTextEntry(in: snapshot), rich.data.count <= richTextByteLimit {
            richData = rich.data
            richUTI = rich.type
        }

        let payload = ClipboardTextPayload(plainText: normalized, richTextData: richData, richTextUTI: richUTI)
        let hash = contentHash(prefix: "text", data: Data(normalized.utf8))
        let byteCount = plainByteCount + (richData?.count ?? 0)
        return .text(payload, contentHash: hash, byteCount: byteCount)
    }

    static func richTextEntry(in snapshot: ClipboardSnapshot) -> ClipboardSnapshot.Entry? {
        snapshot.entries.first { $0.type == ClipboardSnapshot.rtfType || $0.type == ClipboardSnapshot.htmlType }
    }

    // MARK: - Image

    static func imageCapture(from snapshot: ClipboardSnapshot) -> ClipboardCapture? {
        for entry in snapshot.entries where isImageType(entry.type) {
            guard entry.data.count <= imageByteLimit else { continue }
            guard let encoded = normalizedPNG(from: entry.data) else { continue }
            let hash = contentHash(prefix: "image", data: encoded.data)
            let payload = ClipboardImagePayload(pngData: encoded.data, pixelWidth: encoded.width, pixelHeight: encoded.height)
            return .image(payload, contentHash: hash, byteCount: encoded.data.count)
        }
        return nil
    }

    static func isImageType(_ type: String) -> Bool {
        UTType(type)?.conforms(to: .image) ?? false
    }

    /// Decodes any image representation and re-encodes it as a canonical PNG,
    /// returning the PNG bytes plus pixel dimensions. Returns `nil` if undecodable.
    ///
    /// The decoded `CGImage` is redrawn into a standard 8-bit RGBA bitmap before PNG
    /// encoding. This normalizes exotic color models (grayscale+alpha, CMYK, …) that the
    /// ImageIO PNG encoder cannot finalize directly, so dedup hashing on the resulting
    /// PNG bytes stays stable across representations.
    static func normalizedPNG(from data: Data) -> (data: Data, width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) > 0 else {
            return nil
        }
        // P0-1: inspect declared pixel dimensions from metadata *before* decoding pixels
        // so a crafted "decompression bomb" cannot allocate huge bitmaps.
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as NSDictionary?,
              let declaredWidth = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let declaredHeight = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              isWithinPixelBudget(width: declaredWidth, height: declaredHeight),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              isWithinPixelBudget(width: image.width, height: image.height),
              let flattened = flattenToRGBA(image) else {
            return nil
        }
        let width = flattened.width
        let height = flattened.height
        guard isWithinPixelBudget(width: width, height: height) else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output as CFMutableData, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, flattened, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        let pngData = output as Data
        // Re-check the *encoded* PNG size after normalization.
        guard pngData.count <= imageByteLimit else { return nil }
        return (pngData, width, height)
    }

    /// Returns `true` when the pixel dimensions fit both the single-side dimension cap
    /// and the total pixel-count cap. Overflow-safe (dimensions are bounded before multiplying).
    public static func isWithinPixelBudget(width: Int, height: Int) -> Bool {
        guard width > 0, height > 0,
              width <= maxImagePixelDimension,
              height <= maxImagePixelDimension else {
            return false
        }
        return width * height <= maxImagePixelCount
    }

    /// Redraws `image` into a standard 8-bit premultiplied-RGBA bitmap.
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

    // MARK: - Normalization & hashing

    /// Unifies newlines to LF and applies Unicode canonical (NFC) normalization.
    /// Case and surrounding/internal whitespace are preserved.
    public static func normalizeText(_ text: String) -> String {
        let unified = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        return unified.precomposedStringWithCanonicalMapping
    }

    /// Kind-prefixed SHA-256 digest to avoid cross-kind collisions.
    public static func contentHash(prefix: String, data: Data) -> Data {
        var payload = Data(prefix.utf8)
        payload.append(0x00)
        payload.append(data)
        return Data(SHA256.hash(data: payload))
    }

    /// SHA-256 of normalized text content (for dedup).
    public static func textContentHash(_ text: String) -> Data {
        contentHash(prefix: "text", data: Data(normalizeText(text).utf8))
    }

    // MARK: - Ordering

    /// The single canonical ordering: pinned region first, then `copiedAt DESC, sortSeq DESC`.
    public static func isOrderedBefore(_ lhs: ClipboardItem, _ rhs: ClipboardItem) -> Bool {
        if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
        if lhs.copiedAt != rhs.copiedAt { return lhs.copiedAt > rhs.copiedAt }
        return lhs.sortSeq > rhs.sortSeq
    }

    public static func ordered(_ items: [ClipboardItem]) -> [ClipboardItem] {
        items.sorted(by: isOrderedBefore)
    }

    // MARK: - Capacity trimming

    /// IDs that should be auto-evicted to respect `limit`, **never** evicting pinned items.
    /// Only the oldest non-pinned records beyond the available allowance are removed.
    public static func evictedIDs(_ items: [ClipboardItem], limit: Int) -> [Int64] {
        let effectiveLimit = max(0, limit)
        let pinned = items.filter(\.isPinned)
        let nonPinned = items.filter { !$0.isPinned }.sorted(by: isOrderedBefore)
        let allowance = max(0, effectiveLimit - pinned.count)
        guard nonPinned.count > allowance else { return [] }
        return nonPinned.dropFirst(allowance).map(\.id)
    }

    /// Items remaining after capacity trimming, in canonical order.
    public static func trimmed(_ items: [ClipboardItem], limit: Int) -> [ClipboardItem] {
        let evicted = Set(evictedIDs(items, limit: limit))
        return ordered(items.filter { !evicted.contains($0.id) })
    }

    /// Lightweight overload of ``evictedIDs(_:limit:)`` operating on ``ClipboardItemSummary``
    /// values so pruning never needs to load full BLOB rows.
    public static func evictedIDs(_ summaries: [ClipboardItemSummary], limit: Int) -> [Int64] {
        let effectiveLimit = max(0, limit)
        let pinned = summaries.filter(\.isPinned)
        let nonPinned = summaries
            .filter { !$0.isPinned }
            .sorted { lhs, rhs in
                if lhs.copiedAt != rhs.copiedAt { return lhs.copiedAt > rhs.copiedAt }
                return lhs.sortSeq > rhs.sortSeq
            }
        let allowance = max(0, effectiveLimit - pinned.count)
        guard nonPinned.count > allowance else { return [] }
        return nonPinned.dropFirst(allowance).map(\.id)
    }
}
