import AppKit
import LoupeCore
import SwiftUI

/// Borderless native `NSTableView` bridge for the scanned-folders list (General tab).
///
/// The table lives inside a borderless, background-less `NSScrollView` so the whole control
/// reads as one flat card — no "box inside a box" double border — while selection, keyboard
/// navigation, alternating rows and (de)emphasised highlighting stay 100% AppKit-native.
@MainActor
struct ScanDirectoryListView: NSViewRepresentable {
    let directories: [String]
    let missingDirectories: Set<String>
    let selectedDirectory: String?
    let onSelect: (String?) -> Void
    let onOpen: (String) -> Void
    let onDeleteSelected: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeNSView(context: Context) -> ScanDirectoryContainerView {
        let container = ScanDirectoryContainerView()
        let tableView = container.tableView
        let coordinator = context.coordinator
        coordinator.attach(container)

        tableView.dataSource = coordinator
        tableView.delegate = coordinator
        tableView.target = coordinator
        tableView.doubleAction = #selector(Coordinator.tableViewDoubleClicked(_:))
        tableView.onDeleteSelected = { [weak coordinator] in coordinator?.deleteSelected() }

        coordinator.reload(force: true)
        container.updateEmptyState(isEmpty: directories.isEmpty)
        return container
    }

    func updateNSView(_ container: ScanDirectoryContainerView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        container.tableView.onDeleteSelected = { [weak coordinator] in coordinator?.deleteSelected() }
        container.updateEmptyState(isEmpty: directories.isEmpty)
        coordinator.reloadIfNeeded(directories: directories, missingDirectories: missingDirectories)
        coordinator.synchronizeSelection()
    }

    // MARK: - Coordinator

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        var parent: ScanDirectoryListView
        private weak var container: ScanDirectoryContainerView?
        private var lastDirectories: [String]?
        private var lastMissingDirectories: Set<String>?

        init(parent: ScanDirectoryListView) { self.parent = parent }

        private var tableView: ScanDirectoryTableView? { container?.tableView }

        func attach(_ container: ScanDirectoryContainerView) { self.container = container }

        // MARK: Data source

        func numberOfRows(in tableView: NSTableView) -> Int { parent.directories.count }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            let path = parent.directories[row]
            let cellView: ScanDirectoryCellView
            if let existing = tableView.makeView(withIdentifier: ScanDirectoryCellView.identifier, owner: self) as? ScanDirectoryCellView {
                cellView = existing
            } else {
                cellView = ScanDirectoryCellView()
            }
            let normalized = ScanDirectory.normalize(path)
            let fullPath = normalized.isEmpty ? path : normalized
            let display = normalized.isEmpty ? path : (normalized as NSString).abbreviatingWithTildeInPath
            cellView.pathTextField.stringValue = display
            cellView.pathTextField.toolTip = fullPath
            cellView.toolTip = fullPath
            cellView.setAccessibilityLabel(fullPath)
            let isMissing = parent.missingDirectories.contains(path)
            cellView.badgeTextField.stringValue = isMissing ? L10n.Settings.missingFolderBadge() : ""
            cellView.badgeTextField.isHidden = !isMissing
            cellView.needsLayout = true
            return cellView
        }

        // MARK: Delegate

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard let tableView = notification.object as? NSTableView else { return }
            let row = tableView.selectedRow
            let path = row >= 0 && row < parent.directories.count ? parent.directories[row] : nil
            parent.onSelect(path)
        }

        @objc func tableViewDoubleClicked(_ sender: NSTableView) {
            let row = sender.clickedRow
            guard row >= 0, row < parent.directories.count else { return }
            parent.onOpen(parent.directories[row])
        }

        func deleteSelected() {
            guard let tableView, tableView.selectedRow >= 0 else { return }
            parent.onDeleteSelected()
        }

        // MARK: Syncing

        func reloadIfNeeded(directories: [String], missingDirectories: Set<String>) {
            guard directories != lastDirectories || missingDirectories != lastMissingDirectories else { return }
            reload()
        }

        func reload(force: Bool = false) {
            guard let tableView else { return }
            if !force, directoriesUnchanged, missingUnchanged { return }
            lastDirectories = parent.directories
            lastMissingDirectories = parent.missingDirectories
            tableView.reloadData()
            synchronizeSelection()
        }

        private var directoriesUnchanged: Bool { lastDirectories == parent.directories }
        private var missingUnchanged: Bool { lastMissingDirectories == parent.missingDirectories }

        /// Push the model selection into the table without disturbing scroll position
        /// unless the newly selected row is not currently visible.
        func synchronizeSelection() {
            guard let tableView else { return }
            let desiredRow = parent.selectedDirectory.flatMap { parent.directories.firstIndex(of: $0) } ?? -1
            if tableView.selectedRow != desiredRow {
                if desiredRow >= 0 {
                    tableView.selectRowIndexes(IndexSet(integer: desiredRow), byExtendingSelection: false)
                } else {
                    tableView.deselectAll(nil)
                }
                // Only scroll when the synced row is off-screen (e.g. after a reload
                // or a programmatic restore); a row already on screen must not make
                // the list jump.
                if desiredRow >= 0 {
                    let rowRect = tableView.rect(ofRow: desiredRow)
                    let visible = tableView.enclosingScrollView?.contentView.bounds ?? tableView.visibleRect
                    if !visible.intersects(rowRect) {
                        tableView.scrollRowToVisible(desiredRow)
                    }
                }
            }
        }
    }
}

// MARK: - Container

/// Borderless scroll view + centred empty-state label, pinned to the container's bounds.
@MainActor
final class ScanDirectoryContainerView: NSView {
    let tableView: ScanDirectoryTableView
    private let scrollView: NSScrollView
    private let emptyLabel: NSTextField

    override init(frame frameRect: NSRect) {
        let scrollView = NSScrollView()
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.hasHorizontalScroller = false

        let tableView = ScanDirectoryTableView()
        tableView.headerView = nil
        if #available(macOS 11.0, *) {
            tableView.style = .plain
        }
        tableView.rowHeight = 26
        tableView.intercellSpacing = NSSize(width: 0, height: 0)
        tableView.backgroundColor = .clear
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.selectionHighlightStyle = .regular
        tableView.allowsMultipleSelection = false
        tableView.allowsEmptySelection = true

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("ScanDirectoryColumn"))
        column.isEditable = false
        column.minWidth = 50
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)

        scrollView.documentView = tableView

        let emptyLabel = NSTextField(labelWithString: L10n.Settings.emptyFoldersHint())
        emptyLabel.font = NSFont.systemFont(ofSize: 12)
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.alignment = .center
        emptyLabel.lineBreakMode = .byTruncatingTail
        emptyLabel.maximumNumberOfLines = 1

        self.scrollView = scrollView
        self.tableView = tableView
        self.emptyLabel = emptyLabel
        super.init(frame: frameRect)

        addSubview(scrollView)
        addSubview(emptyLabel)
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
            emptyLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            emptyLabel.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 12),
            emptyLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -12)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func updateEmptyState(isEmpty: Bool) {
        emptyLabel.stringValue = L10n.Settings.emptyFoldersHint()
        emptyLabel.isHidden = !isEmpty
    }
}

// MARK: - Table view (keyboard handling)

@MainActor
final class ScanDirectoryTableView: NSTableView {
    var onDeleteSelected: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        let isDeleteKey = event.keyCode == 51 || event.keyCode == 117 // Delete (Backspace) / forward-delete
        let hasNoModifier = event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty
        if isDeleteKey, hasNoModifier, selectedRow >= 0 {
            onDeleteSelected?()
            return
        }
        // Up/down arrow row navigation is native NSTableView behaviour.
        super.keyDown(with: event)
    }
}

// MARK: - Cell view

/// One folder row: folder icon, middle-truncated tilde path, optional "Missing" capsule.
@MainActor
final class ScanDirectoryCellView: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("ScanDirectoryCell")
    let pathTextField: NSTextField
    let badgeTextField: BadgeTextField
    private let folderImageView: NSImageView

    /// AppKit drives this on selection / key-window emphasis changes (synchronously
    /// with the row highlight, no notification lag or flash). Recolouring from it
    /// keeps text/icon/badge in step with the native highlight instead of pinning
    /// hard-coded colours over it.
    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { updateColors(emphasized: backgroundStyle == .emphasized) }
    }

    override init(frame frameRect: NSRect) {
        let folderImageView = NSImageView()
        folderImageView.image = NSImage(
            systemSymbolName: "folder",
            accessibilityDescription: nil
        )?.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 12, weight: .medium))
        folderImageView.contentTintColor = .secondaryLabelColor
        folderImageView.imageScaling = .scaleProportionallyUpOrDown

        let pathTextField = NSTextField()
        pathTextField.isEditable = false
        pathTextField.isSelectable = false
        pathTextField.isBordered = false
        pathTextField.drawsBackground = false
        pathTextField.font = NSFont.systemFont(ofSize: 13)
        pathTextField.textColor = .labelColor
        pathTextField.lineBreakMode = .byTruncatingMiddle
        pathTextField.maximumNumberOfLines = 1

        let badgeTextField = BadgeTextField()
        badgeTextField.isEditable = false
        badgeTextField.isSelectable = false
        badgeTextField.isBordered = false
        badgeTextField.drawsBackground = false
        badgeTextField.font = NSFont.systemFont(ofSize: 10, weight: .medium)
        badgeTextField.alignment = .center
        badgeTextField.maximumNumberOfLines = 1

        self.folderImageView = folderImageView
        self.pathTextField = pathTextField
        self.badgeTextField = badgeTextField
        super.init(frame: frameRect)
        identifier = Self.identifier
        addSubview(folderImageView)
        addSubview(pathTextField)
        addSubview(badgeTextField)
        textField = pathTextField
        imageView = folderImageView
        updateColors(emphasized: false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layout() {
        super.layout()
        let iconSize = NSSize(width: 16, height: 16)
        let iconX: CGFloat = 8
        folderImageView.frame = NSRect(
            x: iconX,
            y: (bounds.height - iconSize.height) / 2,
            width: iconSize.width,
            height: iconSize.height
        )

        let badgeWidth: CGFloat = badgeTextField.isHidden ? 0 : badgeTextField.intrinsicContentSize.width
        let badgeRight: CGFloat = bounds.width - 8
        let badgeHeight: CGFloat = 16
        if !badgeTextField.isHidden {
            badgeTextField.frame = NSRect(
                x: badgeRight - badgeWidth,
                y: (bounds.height - badgeHeight) / 2,
                width: badgeWidth,
                height: badgeHeight
            )
        }

        let textX = iconX + iconSize.width + 7
        let gapAfterText: CGFloat = badgeTextField.isHidden ? 8 : 10
        let textRight = (badgeTextField.isHidden ? bounds.width - 8 : badgeRight - badgeWidth - gapAfterText)
        pathTextField.frame = NSRect(
            x: textX,
            y: (bounds.height - 16) / 2,
            width: max(0, textRight - textX),
            height: 16
        )
    }

    /// Emphasised (selected + key window): follow AppKit's selected-row text colour
    /// instead of pinning a hard-coded colour over the native highlight. Otherwise
    /// fall back to the standard label colours.
    func updateColors(emphasized: Bool) {
        if emphasized {
            pathTextField.textColor = .alternateSelectedControlTextColor
            folderImageView.contentTintColor = .alternateSelectedControlTextColor
        } else {
            pathTextField.textColor = .labelColor
            folderImageView.contentTintColor = .secondaryLabelColor
        }
        badgeTextField.updateColors(emphasized: emphasized)
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: 26)
    }
}

/// Orange "Missing" capsule drawn behind its centred label; flips to white text
/// on the orange fill while its row is the emphasised selection.
@MainActor
final class BadgeTextField: NSTextField {
    private var emphasized = false

    override var intrinsicContentSize: NSSize {
        if stringValue.isEmpty { return NSSize(width: 0, height: 16) }
        let textWidth = (stringValue as NSString).size(withAttributes: [.font: font ?? NSFont.systemFont(ofSize: 10, weight: .medium)]).width
        return NSSize(width: ceil(textWidth) + 12, height: 16)
    }

    func updateColors(emphasized: Bool) {
        if emphasized {
            textColor = .white
        } else {
            textColor = .systemOrange
        }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        if stringValue.isEmpty { return }
        let fill: NSColor = emphasized ? NSColor.systemOrange : NSColor.systemOrange.withAlphaComponent(0.16)
        let path = NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2)
        path.addClip()
        fill.setFill()
        bounds.fill()
        super.draw(dirtyRect)
    }
}
