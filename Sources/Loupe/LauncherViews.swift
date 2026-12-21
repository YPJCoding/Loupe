import AppKit
import LoupeCore

/// Hosts an `NSGlassEffectView` with a rounded shadow path and a `.continuous` hairline border
/// sublayer so cards stay crisp on pure-white backgrounds without touching `glassView.contentView`.
@MainActor
final class GlassCardContainer: NSView {
    let glassView = NSGlassEffectView()
    private let borderLayer = CALayer()
    private let cornerRadius: CGFloat

    init(cornerRadius: CGFloat) {
        self.cornerRadius = cornerRadius
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = false

        glassView.style = .regular
        glassView.cornerRadius = cornerRadius
        glassView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(glassView)
        NSLayoutConstraint.activate([
            glassView.topAnchor.constraint(equalTo: topAnchor),
            glassView.leadingAnchor.constraint(equalTo: leadingAnchor),
            glassView.trailingAnchor.constraint(equalTo: trailingAnchor),
            glassView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])

        borderLayer.cornerRadius = cornerRadius
        borderLayer.cornerCurve = .continuous
        borderLayer.backgroundColor = nil
        borderLayer.zPosition = 10
        borderLayer.actions = ["bounds": NSNull(), "position": NSNull(), "borderColor": NSNull(), "borderWidth": NSNull()]
        layer?.addSublayer(borderLayer)

        updateAppearance()
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        updateGeometry()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateBorderWidth()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateBorderWidth()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateAppearance()
    }

    private func updateGeometry() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        borderLayer.frame = bounds
        guard bounds.width > 0, bounds.height > 0 else {
            layer?.shadowPath = nil
            return
        }
        let radius = min(cornerRadius, min(bounds.width, bounds.height) / 2)
        layer?.shadowPath = CGPath(
            roundedRect: bounds,
            cornerWidth: radius,
            cornerHeight: radius,
            transform: nil
        )
    }

    private func updateBorderWidth() {
        let scale = max(1, window?.backingScaleFactor ?? 2)
        borderLayer.borderWidth = 1 / scale
    }

    private func updateAppearance() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            layer?.shadowColor = NSColor.black.cgColor
            layer?.shadowOpacity = dark ? 0.36 : 0.14
            layer?.shadowRadius = dark ? 16 : 14
            layer?.shadowOffset = CGSize(width: 0, height: dark ? -6 : -5)
            borderLayer.borderColor = (dark ? NSColor.white : .black)
                .withAlphaComponent(dark ? 0.16 : 0.09)
                .cgColor
        }
        updateBorderWidth()
    }
}

@MainActor
final class SearchFieldEditor: NSTextView {
    override init(frame frameRect: NSRect, textContainer container: NSTextContainer?) {
        super.init(frame: frameRect, textContainer: container)
        isFieldEditor = true
        isRichText = false
        allowsUndo = true
        isAutomaticTextCompletionEnabled = false
        isContinuousSpellCheckingEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        smartInsertDeleteEnabled = false
        inlinePredictionType = .no
        mathExpressionCompletionType = .no
        writingToolsBehavior = .none
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
    }

    required init?(coder: NSCoder) { nil }

    override func complete(_ sender: Any?) {
        // Suppress system completion popovers inside the launcher search bar.
    }
}

@MainActor
final class ResultsTableView: NSTableView {
    override var acceptsFirstResponder: Bool { false }
}

/// Cell views that react to row selection (launcher rows and clipboard rows alike).
@MainActor
protocol ResultCellSelectable: AnyObject {
    func setSelected(_ selected: Bool)
}

@MainActor
final class ResultRowView: NSTableRowView {
    static let reuseIdentifier = NSUserInterfaceItemIdentifier("launcherResultRow")

    /// Draws a `1 / scale` hairline at the bottom edge, indented by `12pt`.
    /// Used by the clipboard list to separate the last pinned row from the regular region
    /// without inserting a height-consuming section header row.
    var showsBottomDivider = false {
        didSet {
            guard showsBottomDivider != oldValue else { return }
            needsDisplay = true
        }
    }

    override var isFlipped: Bool { true }

    override var isSelected: Bool {
        didSet {
            guard numberOfColumns > 0 else { return }
            (view(atColumn: 0) as? ResultCellSelectable)?.setSelected(isSelected)
        }
    }

    override func drawSelection(in dirtyRect: NSRect) {
        guard isSelected else { return }
        NSColor.labelColor.withAlphaComponent(0.11).setFill()
        // With cardInset = 10pt, dx/dy = 2pt yields exact 12pt margin on all 4 sides,
        // matching the outer 24pt radius concentrically (24 - 12 = 12pt).
        let highlight = bounds.insetBy(dx: 2, dy: 2)
        NSBezierPath(roundedRect: highlight, xRadius: 12, yRadius: 12).fill()
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard showsBottomDivider, let context = NSGraphicsContext.current?.cgContext else { return }
        let scale = max(1, window?.backingScaleFactor ?? 2)
        let thickness = 1 / scale
        // Symmetric 12pt inset on both sides: row width - 12 (leading) - 12 (trailing).
        let rect = NSRect(
            x: bounds.minX + 12,
            y: bounds.maxY - thickness,
            width: max(0, bounds.width - 24),
            height: thickness
        )
        context.setFillColor(NSColor.separatorColor.cgColor)
        context.fill(rect)
    }
}

// MARK: - Shared row content

/// The shared row body every result list is built from (app search, calculator, clipboard).
///
/// It locks the one geometry every list must agree on, so the text of any row starts at the
/// exact same X:
/// - a `12pt` outer margin on both the leading and the trailing side;
/// - a fixed `32 × 32pt` leading slot holding the app icon / calculator glyph / clipboard source
///   icon / HEX swatch / image thumbnail, all pinned to the slot's left edge;
/// - `12pt` between the leading slot and the two-line text block.
///
/// Cells only supply views for the two slots and text for the title / subtitle; they never
/// declare row layout constraints themselves.
@MainActor
final class LauncherRowContentView: NSView {
    enum Metrics {
        static let horizontalMargin: CGFloat = 12
        static let leadingSlotSide: CGFloat = 32
        static let leadingSlotSpacing: CGFloat = 12
    }

    /// Default title font shared by the app-search and calculator rows.
    static let titleFont = NSFont.systemFont(ofSize: 15, weight: .medium)

    /// The title label (handed to `NSTableCellView.textField` by the owning cell).
    let titleField = NSTextField(labelWithString: "")

    private let leadingSlot = NSView()
    private let subtitleField = NSTextField(labelWithString: "")
    private let subtitleSuffixField = NSTextField(labelWithString: "")
    private let subtitleRow = NSStackView()
    private let textStack = NSStackView()
    private let trailingSlot = NSView()

    private var leadingView: NSView?
    private var trailingView: NSView?
    private var textToTrailingSlot: NSLayoutConstraint!

    init() {
        super.init(frame: .zero)

        titleField.font = LauncherRowContentView.titleFont
        titleField.lineBreakMode = .byTruncatingTail
        titleField.maximumNumberOfLines = 1
        titleField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        subtitleField.font = .systemFont(ofSize: 11.5)
        subtitleField.textColor = .secondaryLabelColor
        subtitleField.lineBreakMode = .byTruncatingTail
        subtitleField.maximumNumberOfLines = 1
        subtitleField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        // The suffix (`· Return to copy`) stays readable: it never truncates.
        subtitleSuffixField.font = .systemFont(ofSize: 11.5)
        subtitleSuffixField.textColor = .secondaryLabelColor
        subtitleSuffixField.setContentHuggingPriority(.required, for: .horizontal)
        subtitleSuffixField.setContentCompressionResistancePriority(.required, for: .horizontal)

        subtitleRow.orientation = .horizontal
        subtitleRow.alignment = .centerY
        subtitleRow.spacing = 4
        subtitleRow.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        subtitleRow.addArrangedSubview(subtitleField)
        subtitleRow.addArrangedSubview(subtitleSuffixField)

        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 1
        textStack.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        textStack.addArrangedSubview(titleField)
        textStack.addArrangedSubview(subtitleRow)

        trailingSlot.setContentHuggingPriority(.required, for: .horizontal)
        trailingSlot.setContentCompressionResistancePriority(.required, for: .horizontal)

        for view in [leadingSlot, textStack, trailingSlot] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }

        textToTrailingSlot = textStack.trailingAnchor.constraint(
            lessThanOrEqualTo: trailingSlot.leadingAnchor,
            constant: -Metrics.leadingSlotSpacing
        )
        NSLayoutConstraint.activate([
            leadingSlot.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Metrics.horizontalMargin),
            leadingSlot.centerYAnchor.constraint(equalTo: centerYAnchor),
            leadingSlot.widthAnchor.constraint(equalToConstant: Metrics.leadingSlotSide),
            leadingSlot.heightAnchor.constraint(equalToConstant: Metrics.leadingSlotSide),
            textStack.leadingAnchor.constraint(equalTo: leadingSlot.trailingAnchor, constant: Metrics.leadingSlotSpacing),
            textStack.centerYAnchor.constraint(equalTo: centerYAnchor),
            textStack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -Metrics.horizontalMargin),
            trailingSlot.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Metrics.horizontalMargin),
            trailingSlot.centerYAnchor.constraint(equalTo: centerYAnchor),
            trailingSlot.heightAnchor.constraint(lessThanOrEqualTo: heightAnchor)
        ])
    }

    required init?(coder: NSCoder) { nil }

    // MARK: Slots

    /// Installs `view` inside the fixed `32 × 32pt` leading slot, pinned to its edges.
    func setLeadingView(_ view: NSView?) {
        guard leadingView !== view else { return }
        leadingView?.removeFromSuperview()
        leadingView = view
        guard let view else { return }
        pin(view, in: leadingSlot)
    }

    /// Installs `view` as the trailing cluster, right-aligned at the `12pt` margin.
    func setTrailingView(_ view: NSView?) {
        guard trailingView !== view else { return }
        trailingView?.removeFromSuperview()
        trailingView = view
        textToTrailingSlot.isActive = view != nil
        guard let view else { return }
        pin(view, in: trailingSlot)
    }

    // MARK: Content

    /// Updates the two-line text block. `subtitleSuffix` is appended to the subtitle line and is
    /// never truncated (used for `· Return to copy` on calculator rows).
    func configure(
        title: String,
        subtitle: String?,
        subtitleSuffix: String? = nil,
        titleFont: NSFont = LauncherRowContentView.titleFont
    ) {
        titleField.font = titleFont
        titleField.stringValue = title
        subtitleField.stringValue = subtitle ?? ""
        subtitleField.isHidden = subtitle == nil
        subtitleSuffixField.stringValue = subtitleSuffix ?? ""
        subtitleSuffixField.isHidden = subtitleSuffix == nil
        subtitleRow.isHidden = subtitle == nil && subtitleSuffix == nil
    }

    private func pin(_ view: NSView, in slot: NSView) {
        view.translatesAutoresizingMaskIntoConstraints = false
        slot.addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: slot.topAnchor),
            view.bottomAnchor.constraint(equalTo: slot.bottomAnchor),
            view.leadingAnchor.constraint(equalTo: slot.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: slot.trailingAnchor)
        ])
    }
}

@MainActor
final class AppResultCell: NSTableCellView, ResultCellSelectable {
    static let reuseIdentifier = NSUserInterfaceItemIdentifier("launcherResult")

    static let calculatorIcon: NSImage? = {
        let configuration = NSImage.SymbolConfiguration(pointSize: 28, weight: .medium)
            .applying(.init(hierarchicalColor: .systemBlue))
        return NSImage(systemSymbolName: "equal.circle.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration)
    }()

    static let placeholderIcon: NSImage? = {
        let configuration = NSImage.SymbolConfiguration(pointSize: 24, weight: .regular)
            .applying(.init(hierarchicalColor: .tertiaryLabelColor))
        return NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration)
    }()

    private let content = LauncherRowContentView()
    private let icon = NSImageView()
    private let shortcut = NSImageView()
    var representedPath: String?

    init() {
        super.init(frame: .zero)
        imageView = icon
        textField = content.titleField
        icon.imageScaling = .scaleProportionallyUpOrDown
        shortcut.image = NSImage(systemSymbolName: "return", accessibilityDescription: L10n.Launcher.returnKeyAccessibility())?
            .withSymbolConfiguration(.init(pointSize: 12, weight: .medium))
        shortcut.contentTintColor = .secondaryLabelColor
        shortcut.translatesAutoresizingMaskIntoConstraints = false
        shortcut.widthAnchor.constraint(equalToConstant: 16).isActive = true

        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: topAnchor),
            content.bottomAnchor.constraint(equalTo: bottomAnchor),
            content.leadingAnchor.constraint(equalTo: leadingAnchor),
            content.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])
        content.setLeadingView(icon)
        content.setTrailingView(shortcut)
    }

    required init?(coder: NSCoder) { nil }

    func configure(
        title: String,
        subtitle: String?,
        subtitleSuffix: String? = nil,
        icon: NSImage?,
        representedPath: String? = nil
    ) {
        self.representedPath = representedPath
        self.icon.image = icon
        content.configure(title: title, subtitle: subtitle, subtitleSuffix: subtitleSuffix)
    }

    func updateIcon(_ image: NSImage, forPath path: String) {
        guard representedPath == path else { return }
        icon.image = image
    }

    func setSelected(_ selected: Bool) {
        shortcut.isHidden = !selected
    }
}
