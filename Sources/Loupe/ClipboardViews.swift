import AppKit
import LoupeClipboard
import LoupeCore

// MARK: - Source app icon / name lookup

/// Resolves (and caches) the small source-app icon + display name shown in a clipboard row.
///
/// Everything is cached by bundle id so scrolling never hits the file system twice.
@MainActor
final class ClipboardSourceIconProvider {
    static let shared = ClipboardSourceIconProvider()

    private let iconCache = NSCache<NSString, NSImage>()
    private var resolvedURLs: [String: URL?] = [:]
    private var displayNames: [String: String?] = [:]

    private init() {
        iconCache.countLimit = 64
    }

    func icon(forBundleID bundleID: String?) -> NSImage? {
        guard let bundleID, !bundleID.isEmpty else { return nil }
        if let cached = iconCache.object(forKey: bundleID as NSString) {
            return cached
        }
        guard let url = applicationURL(forBundleID: bundleID) else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        icon.size = NSSize(width: 32, height: 32)
        iconCache.setObject(icon, forKey: bundleID as NSString)
        return icon
    }

    func displayName(forBundleID bundleID: String?) -> String? {
        guard let bundleID, !bundleID.isEmpty else { return nil }
        if let cached = displayNames[bundleID] { return cached }
        var name: String?
        if let url = applicationURL(forBundleID: bundleID) {
            let localized = (try? url.resourceValues(forKeys: [.localizedNameKey]))?.localizedName
            name = localized ?? url.deletingPathExtension().lastPathComponent
        }
        displayNames[bundleID] = name
        return name
    }

    private func applicationURL(forBundleID bundleID: String) -> URL? {
        if let cached = resolvedURLs[bundleID] { return cached }
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        resolvedURLs[bundleID] = url
        return url
    }
}

// MARK: - Hairline helpers

/// Draws a `1 / scale` pt hairline. Used for the pinned-region divider and the footer rule.
@MainActor
final class HairlineView: NSView {
    var color: NSColor = .separatorColor { didSet { needsDisplay = true } }
    var horizontalInset: CGFloat = 0 { didSet { needsDisplay = true } }

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let scale = max(1, window?.backingScaleFactor ?? 2)
        let thickness = 1 / scale
        let rect = NSRect(
            x: bounds.minX + horizontalInset,
            y: bounds.midY - thickness / 2,
            width: max(0, bounds.width - 2 * horizontalInset),
            height: thickness
        )
        context.setFillColor(color.cgColor)
        context.fill(rect)
    }
}

// MARK: - Color swatch

/// Color swatch filling the row's leading slot (`32 × 32pt`) with rounded (`8pt`) corners and a
/// 1px adaptive stroke that stays visible against both pure-white and pure-black glass backgrounds.
@MainActor
final class ColorSwatchView: NSView {
    private var fillColor: NSColor = .clear
    private var appearanceIsDark = false

    override var wantsUpdateLayer: Bool { false }

    func configure(color: HexColor) {
        fillColor = NSColor(
            srgbRed: color.red,
            green: color.green,
            blue: color.blue,
            alpha: color.alpha
        )
        needsDisplay = true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        appearanceIsDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let scale = max(1, window?.backingScaleFactor ?? 2)
        let radius = min(8, min(bounds.width, bounds.height) / 2)
        let shape = CGPath(roundedRect: bounds, cornerWidth: radius, cornerHeight: radius, transform: nil)

        context.saveGState()
        context.addPath(shape)
        context.clip()

        if fillColor.alphaComponent < 0.999 {
            drawCheckerboard(in: context)
        }
        context.setFillColor(fillColor.cgColor)
        context.fill(bounds)
        context.restoreGState()

        // Adaptive anti-blend stroke: strengthen it when the fill is close to the glass tone.
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let backgroundLuminance: CGFloat = dark ? 0.06 : 0.96
        let fillLuminance = Self.luminance(of: fillColor)
        let contrast = abs(fillLuminance - backgroundLuminance)
        let alpha: CGFloat = contrast < 0.2 ? (dark ? 0.55 : 0.30) : (dark ? 0.24 : 0.14)
        let strokeColor = (dark ? NSColor.white : NSColor.black).withAlphaComponent(alpha).cgColor
        context.setStrokeColor(strokeColor)
        context.setLineWidth(1 / scale)
        let insetShape = CGPath(
            roundedRect: bounds.insetBy(dx: 0.5 / scale, dy: 0.5 / scale),
            cornerWidth: radius,
            cornerHeight: radius,
            transform: nil
        )
        context.addPath(insetShape)
        context.strokePath()
    }

    private func drawCheckerboard(in context: CGContext) {
        let cell: CGFloat = 4
        let light = CGColor(gray: 1, alpha: 1)
        let dark = CGColor(gray: 0.78, alpha: 1)
        var row = 0
        var y: CGFloat = 0
        while y < bounds.height {
            var column = 0
            var x: CGFloat = 0
            while x < bounds.width {
                context.setFillColor((row + column) % 2 == 0 ? light : dark)
                context.fill(CGRect(x: x, y: y, width: cell, height: cell))
                x += cell
                column += 1
            }
            y += cell
            row += 1
        }
    }

    private static func luminance(of color: NSColor) -> CGFloat {
        let converted = color.usingColorSpace(.sRGB) ?? color
        return 0.2126 * converted.redComponent
            + 0.7152 * converted.greenComponent
            + 0.0722 * converted.blueComponent
    }
}

// MARK: - Thumbnail view

/// Rounded (`6pt`) thumbnail filling the row's leading slot (`32 × 32pt`) — the cached 4:3
/// thumbnail is cropped with `scaleAspectFill` — with a subtle backing plate for transparent PNGs
/// and a 1px anti-blend stroke.
@MainActor
final class ClipboardThumbnailView: NSView {
    private var image: NSImage?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.contentsGravity = .resizeAspectFill
        updateAppearance()
    }

    required init?(coder: NSCoder) { nil }

    func setImage(_ image: NSImage?) {
        guard self.image !== image else { return }
        self.image = image
        var proposed = NSRect(origin: .zero, size: bounds.size)
        let cgImage = image?.cgImage(forProposedRect: &proposed, context: nil, hints: nil)
        layer?.contents = cgImage
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateAppearance()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateAppearance()
    }

    private func updateAppearance() {
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let scale = max(1, window?.backingScaleFactor ?? 2)
        // Transparent-backing plate so letterboxed/alpha PNGs still read as an image.
        layer?.backgroundColor = (dark ? NSColor.white.withAlphaComponent(0.08)
                                       : NSColor.white.withAlphaComponent(0.86)).cgColor
        layer?.borderWidth = 1 / scale
        layer?.borderColor = (dark ? NSColor.white : NSColor.black)
            .withAlphaComponent(dark ? 0.22 : 0.12)
            .cgColor
    }
}

// MARK: - Clipboard result cell

/// Row view for the three clipboard row kinds (text / HEX color / image).
///
/// Every kind reuses ``LauncherRowContentView``, so the `32 × 32pt` leading slot, the `12pt`
/// margins and the text origin are identical to the app-search rows. The slot swaps between the
/// source app icon, the HEX swatch and the image thumbnail; the trailing cluster holds `pin.fill`
/// + monospaced relative time, swapping the time for a `return` glyph when the row is selected.
@MainActor
final class ClipboardResultCell: NSTableCellView, ResultCellSelectable {
    static let reuseIdentifier = NSUserInterfaceItemIdentifier("clipboardResult")

    private let content = LauncherRowContentView()
    private let appIconView = NSImageView()
    private let colorSwatch = ColorSwatchView()
    private let thumbnailView = ClipboardThumbnailView()

    private let pinIcon = NSImageView()
    private let timeLabel = NSTextField(labelWithString: "")
    private let previewHint = NSStackView()
    private let returnIcon = NSImageView()
    private let trailing = NSStackView()

    private var representedHash: Data?
    private var isImageRow = false
    private var isSelectedRow = false

    init() {
        super.init(frame: .zero)
        textField = content.titleField
        appIconView.imageScaling = .scaleProportionallyUpOrDown

        pinIcon.image = NSImage(systemSymbolName: "pin.fill", accessibilityDescription: L10n.Clipboard.pinnedAccessibility())?
            .withSymbolConfiguration(.init(pointSize: 9, weight: .semibold))
        pinIcon.contentTintColor = .secondaryLabelColor
        pinIcon.setAccessibilityLabel(L10n.Clipboard.pinnedAccessibility())

        timeLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        timeLabel.textColor = .tertiaryLabelColor
        timeLabel.alignment = .right
        timeLabel.setContentHuggingPriority(.required, for: .horizontal)
        timeLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        let eye = NSImageView()
        eye.image = NSImage(systemSymbolName: "eye", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .medium))
        eye.contentTintColor = .tertiaryLabelColor
        let space = NSTextField(labelWithString: "Space")
        space.font = .systemFont(ofSize: 10.5, weight: .medium)
        space.textColor = .tertiaryLabelColor
        previewHint.orientation = .horizontal
        previewHint.alignment = .centerY
        previewHint.spacing = 3
        previewHint.addArrangedSubview(eye)
        previewHint.addArrangedSubview(space)

        returnIcon.image = NSImage(systemSymbolName: "return", accessibilityDescription: L10n.Launcher.returnKeyAccessibility())?
            .withSymbolConfiguration(.init(pointSize: 12, weight: .medium))
        returnIcon.contentTintColor = .secondaryLabelColor
        returnIcon.setContentHuggingPriority(.required, for: .horizontal)

        trailing.orientation = .horizontal
        trailing.alignment = .centerY
        trailing.spacing = 6
        trailing.setContentHuggingPriority(.required, for: .horizontal)
        trailing.setContentCompressionResistancePriority(.required, for: .horizontal)
        for view in [pinIcon, timeLabel, previewHint, returnIcon] {
            trailing.addArrangedSubview(view)
        }

        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: topAnchor),
            content.bottomAnchor.constraint(equalTo: bottomAnchor),
            content.leadingAnchor.constraint(equalTo: leadingAnchor),
            content.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])
        content.setTrailingView(trailing)
    }

    required init?(coder: NSCoder) { nil }

    // MARK: Configuration

    func configure(
        item: ClipboardItem,
        hex: HexColor?,
        sourceName: String?,
        sourceIcon: NSImage?,
        thumbnailCache: ClipboardThumbnailCache?,
        scale: CGFloat,
        now: Date = Date()
    ) {
        representedHash = item.contentHash
        isImageRow = item.kind == .image

        let title: String
        let subtitle: String
        var titleFont = NSFont.systemFont(ofSize: 14, weight: .medium)

        switch item.kind {
        case .text:
            if let hex {
                content.setLeadingView(colorSwatch)
                colorSwatch.configure(color: hex)
                title = hex.canonicalHex
                titleFont = .monospacedSystemFont(ofSize: 14, weight: .medium)
                subtitle = L10n.Clipboard.colorSubtitle(
                    red: hex.red255,
                    green: hex.green255,
                    blue: hex.blue255,
                    alpha: hex.alpha255
                )
            } else {
                content.setLeadingView(appIconView)
                appIconView.image = sourceIcon ?? Self.fallbackTextIcon
                appIconView.contentTintColor = sourceIcon == nil ? .secondaryLabelColor : nil
                let text = item.plainText ?? ""
                let preview = Self.textPreview(for: text)
                title = preview.title
                subtitle = L10n.Clipboard.textSubtitle(
                    lineCount: preview.lineCount,
                    characterCount: preview.characterCount,
                    truncated: preview.isTruncated,
                    source: sourceName
                )
            }
        case .image:
            content.setLeadingView(thumbnailView)
            thumbnailView.setImage(nil)
            if let cache = thumbnailCache, !item.contentHash.isEmpty {
                if let cached = cache.cachedThumbnail(forHash: item.contentHash, scale: scale) {
                    thumbnailView.setImage(cached)
                } else {
                    let hash = item.contentHash
                    cache.loadThumbnail(forHash: hash, scale: scale) { [weak self] image in
                        guard let self, self.representedHash == hash else { return }
                        self.thumbnailView.setImage(image)
                    }
                }
            }
            title = L10n.Clipboard.imageTitle(
                width: item.imageWidth ?? 0,
                height: item.imageHeight ?? 0
            )
            subtitle = L10n.Clipboard.imageSubtitle(
                byteCount: item.byteCount,
                source: sourceName
            )
        }

        content.configure(title: title, subtitle: subtitle, titleFont: titleFont)
        pinIcon.isHidden = !item.isPinned
        timeLabel.stringValue = L10n.Clipboard.relativeTime(since: item.copiedAt, now: now)
        applySelectionState()
    }

    func setSelected(_ selected: Bool) {
        guard isSelectedRow != selected else { return }
        isSelectedRow = selected
        applySelectionState()
    }

    private func applySelectionState() {
        timeLabel.isHidden = isSelectedRow
        returnIcon.isHidden = !isSelectedRow
        previewHint.isHidden = !(isSelectedRow && isImageRow)
    }

    // MARK: Text helpers

    private static let fallbackTextIcon: NSImage? = {
        let configuration = NSImage.SymbolConfiguration(pointSize: 20, weight: .regular)
        return NSImage(systemSymbolName: "doc.plaintext", accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration)
    }()

    /// Bounded preview statistics for a text record.
    ///
    /// Text records may be up to 2 MB; nothing here may trigger an O(n) grapheme-cluster scan on
    /// the main thread while a row is configured. Every statistic is derived from at most the
    /// first `scanLimit` characters (and the title from the first `titleLimit` of those).
    struct TextPreview: Equatable {
        let title: String
        let lineCount: Int
        let characterCount: Int
        let isTruncated: Bool
    }

    static func textPreview(for text: String, titleLimit: Int = 240, scanLimit: Int = 2048) -> TextPreview {
        let scan: Substring
        let isTruncated: Bool
        if let end = text.index(text.startIndex, offsetBy: scanLimit, limitedBy: text.endIndex),
           end < text.endIndex {
            scan = text[text.startIndex..<end]
            isTruncated = true
        } else {
            scan = text[...]
            isTruncated = false
        }
        let lineCount = scan.reduce(into: 1) { count, character in
            if character == "\n" { count += 1 }
        }
        return TextPreview(
            title: displayTitle(from: scan, limit: titleLimit),
            lineCount: lineCount,
            characterCount: scan.count,
            isTruncated: isTruncated
        )
    }

    /// Collapses every newline / tab of a bounded prefix into a single space so the main title
    /// stays one line.
    private static func displayTitle(from scan: Substring, limit: Int) -> String {
        scan.prefix(limit)
            .split(whereSeparator: { $0 == "\n" || $0 == "\r" })
            .joined(separator: " ")
            .replacingOccurrences(of: "\t", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - Footer bar

/// `28pt` minimal footer embedded at the bottom of the results card: a very light record
/// count on the left and a context-sensitive action hint on the right.
@MainActor
final class ClipboardFooterBar: NSView {
    private let separator = HairlineView()
    private let countLabel = NSTextField(labelWithString: "")
    private let hintLabel = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        separator.translatesAutoresizingMaskIntoConstraints = false
        separator.horizontalInset = 15
        countLabel.font = .monospacedDigitSystemFont(ofSize: 10.5, weight: .regular)
        countLabel.textColor = .tertiaryLabelColor
        hintLabel.font = .systemFont(ofSize: 10.5, weight: .regular)
        hintLabel.textColor = .tertiaryLabelColor
        hintLabel.lineBreakMode = .byTruncatingTail
        for view in [separator, countLabel, hintLabel] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        countLabel.setContentHuggingPriority(.required, for: .horizontal)
        countLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        NSLayoutConstraint.activate([
            separator.topAnchor.constraint(equalTo: topAnchor),
            separator.leadingAnchor.constraint(equalTo: leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: trailingAnchor),
            separator.heightAnchor.constraint(equalToConstant: 1),
            countLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            countLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            hintLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            hintLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            hintLabel.leadingAnchor.constraint(greaterThanOrEqualTo: countLabel.trailingAnchor, constant: 10)
        ])
    }

    required init?(coder: NSCoder) { nil }

    func update(shown: Int, limit: Int, isImageRow: Bool) {
        countLabel.stringValue = L10n.Clipboard.footerCount(shown, limit: limit)
        hintLabel.stringValue = isImageRow
            ? L10n.Clipboard.footerHintImage()
            : L10n.Clipboard.footerHintText()
    }
}

// MARK: - Empty state

/// Minimal empty-state card shown in clipboard mode when there is nothing to display
/// (no history yet / history disabled / query matched nothing).
@MainActor
final class ClipboardEmptyStateView: NSView {
    private let titleLabel = NSTextField(labelWithString: "")
    private let subtitleLabel = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        titleLabel.textColor = .secondaryLabelColor
        titleLabel.alignment = .center
        subtitleLabel.font = .systemFont(ofSize: 11.5)
        subtitleLabel.textColor = .tertiaryLabelColor
        subtitleLabel.alignment = .center
        subtitleLabel.maximumNumberOfLines = 2
        subtitleLabel.lineBreakMode = .byWordWrapping

        let stack = NSStackView(views: [titleLabel, subtitleLabel])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -24)
        ])
    }

    required init?(coder: NSCoder) { nil }

    func configure(title: String, subtitle: String) {
        titleLabel.stringValue = title
        subtitleLabel.stringValue = subtitle
    }
}
