import AppKit
import LoupeCore

@MainActor
enum SettingsLayout {
    static let width: CGFloat = 470
    static let pageInset: CGFloat = 20
    static let cardInset: CGFloat = 14
    static let titleInset: CGFloat = 12
    static let cardWidth = width - 2 * pageInset
    static let rowWidth = cardWidth - titleInset - cardInset

    static func makeSeparator() -> NSBox {
        let separator = NSBox()
        separator.boxType = .separator
        return separator
    }

    static func flexibleSpacer() -> NSView {
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        spacer.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        return spacer
    }

    static func verticalStack(spacing: CGFloat) -> NSStackView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = spacing
        return stack
    }

    static func horizontalStack(_ views: [NSView]) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 6
        return stack
    }

    static func append(_ view: NSView, to stack: NSStackView) {
        view.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(view)
        view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }

    static func pin(
        _ view: NSView,
        to interior: NSView,
        horizontal: CGFloat = 0,
        vertical: CGFloat = 0,
        leading: CGFloat? = nil
    ) {
        view.translatesAutoresizingMaskIntoConstraints = false
        interior.addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: interior.topAnchor, constant: vertical),
            view.leadingAnchor.constraint(equalTo: interior.leadingAnchor, constant: leading ?? horizontal),
            view.trailingAnchor.constraint(equalTo: interior.trailingAnchor, constant: -horizontal),
            view.bottomAnchor.constraint(equalTo: interior.bottomAnchor, constant: -vertical)
        ])
    }
}

@MainActor
final class SettingsCardView: NSView {
    override var wantsUpdateLayer: Bool { true }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 12
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 0.5
        layer?.masksToBounds = true
    }

    required init?(coder: NSCoder) { nil }

    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            layer?.backgroundColor = NSColor.white.withAlphaComponent(dark ? 0.055 : 0.74).cgColor
            layer?.borderColor = (dark ? NSColor.white : .black).withAlphaComponent(dark ? 0.13 : 0.12).cgColor
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

@MainActor
final class ScanDirectoryTableView: NSTableView {
    var deleteAction: Selector?

    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let isDeleteKey = event.keyCode == 51 || event.keyCode == 117
        if isDeleteKey, modifiers.isEmpty, selectedRow >= 0,
           let deleteAction, sendAction(deleteAction, to: target) {
            return
        }
        super.keyDown(with: event)
    }
}

@MainActor
private final class StatusBadgeView: NSView {
    override var wantsUpdateLayer: Bool { true }
    private let label = NSTextField(labelWithString: "")

    init(text: String) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 5
        layer?.cornerCurve = .continuous
        label.stringValue = text
        label.font = .systemFont(ofSize: 10, weight: .medium)
        label.textColor = .systemOrange
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6)
        ])
    }

    required init?(coder: NSCoder) { nil }

    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.systemOrange.withAlphaComponent(0.14).cgColor
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

@MainActor
final class ScanDirectoryCell: NSTableCellView {
    static let reuseIdentifier = NSUserInterfaceItemIdentifier("scanDirectoryCell")

    private let folder = NSImageView()
    private let pathLabel = NSTextField(labelWithString: "")
    private let missingBadge = StatusBadgeView(text: L10n.Settings.missingFolderBadge())

    init() {
        super.init(frame: .zero)
        textField = pathLabel
        folder.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 12, weight: .medium))
        folder.contentTintColor = .secondaryLabelColor
        folder.widthAnchor.constraint(equalToConstant: 16).isActive = true
        pathLabel.lineBreakMode = .byTruncatingMiddle
        pathLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        missingBadge.setContentCompressionResistancePriority(.required, for: .horizontal)

        let row = NSStackView(views: [folder, pathLabel, SettingsLayout.flexibleSpacer(), missingBadge])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 7
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: SettingsLayout.titleInset),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            row.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    required init?(coder: NSCoder) { nil }

    func configure(path: String, missing: Bool) {
        let fullPath = ScanDirectory.normalize(path)
        let display = fullPath.isEmpty ? path : (fullPath as NSString).abbreviatingWithTildeInPath
        pathLabel.stringValue = display
        toolTip = fullPath.isEmpty ? path : fullPath
        missingBadge.isHidden = !missing
    }
}

@MainActor
final class SettingsLinkButton: NSButton {
    private let linkTitle: String
    private var hoverTrackingArea: NSTrackingArea?
    private var isHovered = false {
        didSet {
            guard isHovered != oldValue else { return }
            updateLinkStyle()
        }
    }

    init(title: String, symbol: String? = nil, toolTip: String, target: AnyObject?, action: Selector?) {
        self.linkTitle = title
        super.init(frame: .zero)
        self.target = target
        self.action = action
        self.toolTip = toolTip
        setAccessibilityRole(.link)
        setAccessibilityLabel(toolTip)
        isBordered = false
        controlSize = .small
        if let symbol {
            image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 9, weight: .medium))
            imagePosition = .imageTrailing
        }
        updateLinkStyle()
    }

    required init?(coder: NSCoder) { nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTrackingArea {
            removeTrackingArea(hoverTrackingArea)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        isHovered = true
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        isHovered = false
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func sendAction(_ action: Selector?, to target: Any?) -> Bool {
        isHovered = false
        return super.sendAction(action, to: target)
    }

    private func updateLinkStyle() {
        let color: NSColor = isHovered ? .labelColor : .secondaryLabelColor
        var attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11),
            .foregroundColor: color
        ]
        if isHovered {
            attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
        }
        attributedTitle = NSAttributedString(string: linkTitle, attributes: attributes)
        contentTintColor = color
    }
}
