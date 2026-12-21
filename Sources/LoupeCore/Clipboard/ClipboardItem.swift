import Foundation

/// What kind of content a clipboard record represents.
public enum ClipboardItemKind: String, Codable, Sendable, CaseIterable {
    case text
    case image
}

/// A parsed, framework-free HEX color value (`#RGB`, `#RRGGBB`, `#RRGGBBAA`).
///
/// Components are stored as normalized `0...1` doubles so SwiftUI / AppKit layers in
/// later milestones can build `NSColor` / `Color` without re-parsing. Never holds
/// `NSColor` itself, keeping `LoupeCore` AppKit-free.
public struct HexColor: Equatable, Hashable, Sendable {
    public let red: Double
    public let green: Double
    public let blue: Double
    public let alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    public var red255: Int { Int((red * 255).rounded()) }
    public var green255: Int { Int((green * 255).rounded()) }
    public var blue255: Int { Int((blue * 255).rounded()) }
    public var alpha255: Int { Int((alpha * 255).rounded()) }

    /// `true` when the value is not fully opaque.
    public var hasAlpha: Bool { alpha < 1 }

    /// Canonical uppercase representation: `#RRGGBB`, or `#RRGGBBAA` when translucent.
    public var canonicalHex: String {
        if hasAlpha {
            return String(format: "#%02X%02X%02X%02X", red255, green255, blue255, alpha255)
        }
        return String(format: "#%02X%02X%02X", red255, green255, blue255)
    }
}

/// The textual representation of a text clipboard record.
public struct ClipboardTextPayload: Equatable, Sendable {
    /// Newline-unified (LF) + Unicode-normalized plain text used for search & display.
    public let plainText: String
    /// Optional original rich text (RTF / HTML) kept within the size budget for原格式 pasting.
    public let richTextData: Data?
    /// UTI describing ``richTextData`` (e.g. `public.rtf` / `public.html`).
    public let richTextUTI: String?

    public init(plainText: String, richTextData: Data? = nil, richTextUTI: String? = nil) {
        self.plainText = plainText
        self.richTextData = richTextData
        self.richTextUTI = richTextUTI
    }
}

/// The image representation of an image clipboard record, already normalized to PNG.
public struct ClipboardImagePayload: Equatable, Sendable {
    /// Normalized PNG bytes (uniform encoding so SHA-256 dedup is stable).
    public let pngData: Data
    public let pixelWidth: Int
    public let pixelHeight: Int

    public init(pngData: Data, pixelWidth: Int, pixelHeight: Int) {
        self.pngData = pngData
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
    }
}

/// Type-erased payload of a clipboard capture.
public enum ClipboardPayload: Equatable, Sendable {
    case text(ClipboardTextPayload)
    case image(ClipboardImagePayload)
}

/// A single persisted clipboard history record. Pure `Sendable` value type — no
/// `NSImage` / `NSColor` / `NSPasteboard` references so it can cross concurrency
/// domains and be stored by the `ClipboardRepository` / `ClipboardDatabase`.
public struct ClipboardItem: Identifiable, Equatable, Sendable {
    public let id: Int64
    public let kind: ClipboardItemKind
    public let copiedAt: Date
    /// Strictly increasing sequence used as a stable tie-breaker for equal timestamps.
    public let sortSeq: Int64
    public let isPinned: Bool
    public let plainText: String?
    public let richTextData: Data?
    public let richTextUTI: String?
    /// Path relative to the clipboard base directory, e.g. `Images/<hash>.png`.
    public let imageRelativePath: String?
    public let imageWidth: Int?
    public let imageHeight: Int?
    public let sourceBundleID: String?
    /// SHA-256 digest of the normalized content (kind-prefixed to avoid collisions).
    public let contentHash: Data
    public let byteCount: Int

    public init(
        id: Int64 = 0,
        kind: ClipboardItemKind,
        copiedAt: Date,
        sortSeq: Int64 = 0,
        isPinned: Bool = false,
        plainText: String? = nil,
        richTextData: Data? = nil,
        richTextUTI: String? = nil,
        imageRelativePath: String? = nil,
        imageWidth: Int? = nil,
        imageHeight: Int? = nil,
        sourceBundleID: String? = nil,
        contentHash: Data,
        byteCount: Int = 0
    ) {
        self.id = id
        self.kind = kind
        self.copiedAt = copiedAt
        self.sortSeq = sortSeq
        self.isPinned = isPinned
        self.plainText = plainText
        self.richTextData = richTextData
        self.richTextUTI = richTextUTI
        self.imageRelativePath = imageRelativePath
        self.imageWidth = imageWidth
        self.imageHeight = imageHeight
        self.sourceBundleID = sourceBundleID
        self.contentHash = contentHash
        self.byteCount = byteCount
    }

    /// The payload reconstructed from stored fields (for display / paste in later milestones).
    public var payload: ClipboardPayload? {
        switch kind {
        case .text:
            guard let plainText else { return nil }
            return .text(ClipboardTextPayload(plainText: plainText, richTextData: richTextData, richTextUTI: richTextUTI))
        case .image:
            return nil // PNG bytes are stored on disk; resolved by the image store.
        }
    }

    /// Detects a HEX color token embedded in a text record, if any.
    public var detectedHexColor: HexColor? {
        guard kind == .text, let plainText else { return nil }
        return HexColorParser.firstColor(in: plainText)
    }
}

/// A lightweight projection of a ``ClipboardItem`` that omits large text / rich-text
/// columns. Used by pruning and orphan-file cleanup so those hot paths never read the
/// multi-megabyte `plain_text` / `rich_text_data` BLOBs for the whole table.
public struct ClipboardItemSummary: Equatable, Sendable {
    public let id: Int64
    public let kind: ClipboardItemKind
    public let copiedAt: Date
    public let sortSeq: Int64
    public let isPinned: Bool
    public let imageRelativePath: String?
    public let contentHash: Data

    public init(
        id: Int64,
        kind: ClipboardItemKind,
        copiedAt: Date,
        sortSeq: Int64,
        isPinned: Bool,
        imageRelativePath: String?,
        contentHash: Data
    ) {
        self.id = id
        self.kind = kind
        self.copiedAt = copiedAt
        self.sortSeq = sortSeq
        self.isPinned = isPinned
        self.imageRelativePath = imageRelativePath
        self.contentHash = contentHash
    }
}
