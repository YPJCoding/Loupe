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

@MainActor
final class ResultRowView: NSTableRowView {
    static let reuseIdentifier = NSUserInterfaceItemIdentifier("launcherResultRow")

    override var isSelected: Bool {
        didSet {
            guard numberOfColumns > 0 else { return }
            (view(atColumn: 0) as? AppResultCell)?.setSelected(isSelected)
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
}

@MainActor
final class AppResultCell: NSTableCellView {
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

    private let icon = NSImageView()
    private let name = NSTextField(labelWithString: "")
    private let secondary = NSTextField(labelWithString: "")
    private let secondarySuffix = NSTextField(labelWithString: "")
    private let secondaryRow = NSStackView()
    private let shortcut = NSImageView()
    var representedPath: String?

    init() {
        super.init(frame: .zero)
        imageView = icon
        textField = name
        icon.imageScaling = .scaleProportionallyUpOrDown
        name.font = .systemFont(ofSize: 15, weight: .medium)
        name.lineBreakMode = .byTruncatingTail
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        secondary.font = .systemFont(ofSize: 11.5)
        secondary.textColor = .secondaryLabelColor
        secondary.lineBreakMode = .byTruncatingTail
        secondary.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        secondarySuffix.font = .systemFont(ofSize: 11.5)
        secondarySuffix.textColor = .secondaryLabelColor
        secondarySuffix.setContentCompressionResistancePriority(.required, for: .horizontal)
        secondarySuffix.setContentHuggingPriority(.required, for: .horizontal)
        secondaryRow.orientation = .horizontal
        secondaryRow.alignment = .centerY
        secondaryRow.spacing = 4
        secondaryRow.addArrangedSubview(secondary)
        secondaryRow.addArrangedSubview(secondarySuffix)
        secondaryRow.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        shortcut.image = NSImage(systemSymbolName: "return", accessibilityDescription: L10n.Launcher.returnKeyAccessibility())?
            .withSymbolConfiguration(.init(pointSize: 12, weight: .medium))
        shortcut.contentTintColor = .secondaryLabelColor

        let labels = NSStackView(views: [name, secondaryRow])
        labels.orientation = .vertical
        labels.alignment = .leading
        labels.spacing = 1
        labels.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        for view in [icon, labels, shortcut] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 32),
            icon.heightAnchor.constraint(equalToConstant: 32),
            labels.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 12),
            labels.centerYAnchor.constraint(equalTo: centerYAnchor),
            labels.trailingAnchor.constraint(lessThanOrEqualTo: shortcut.leadingAnchor, constant: -12),
            shortcut.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            shortcut.centerYAnchor.constraint(equalTo: centerYAnchor),
            shortcut.widthAnchor.constraint(equalToConstant: 16)
        ])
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
        name.stringValue = title
        secondary.stringValue = subtitle ?? ""
        secondary.isHidden = subtitle == nil
        secondarySuffix.stringValue = subtitleSuffix ?? ""
        secondarySuffix.isHidden = subtitleSuffix == nil
        secondaryRow.isHidden = subtitle == nil && subtitleSuffix == nil
    }

    func updateIcon(_ image: NSImage, forPath path: String) {
        guard representedPath == path else { return }
        icon.image = image
    }

    func setSelected(_ selected: Bool) {
        shortcut.isHidden = !selected
    }
}
