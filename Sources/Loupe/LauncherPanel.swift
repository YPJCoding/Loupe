import AppKit
import LoupeClipboard
import LoupeCore

@MainActor
final class LauncherPanel: NSPanel, NSWindowDelegate, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate {
    enum HideReason {
        case dismissed
        case launchedApplication
    }

    /// The two mutually exclusive content modes. They share the same Liquid Glass chrome,
    /// position memory and drag behaviour, but their data sources and search models are
    /// completely isolated (no cross-contamination between app search and clipboard history).
    enum PanelMode {
        case applications
        case clipboard
    }

    /// Recording state of the clipboard coordinator, mirrored here for chrome decisions.
    enum ClipboardAvailability {
        case disabled
        case recording
    }

    /// How a record is written back to the system pasteboard.
    ///
    /// Return always pastes as plain text (images stay images). Keeping the original rich
    /// representation is an explicit per-record choice — there is no global switch.
    private enum ClipboardFormatChoice {
        /// `↵` — plain text for text records, PNG for images.
        case plainText
        /// `⇧↵` / context menu — keep rich text when the record actually carries some.
        case originalFormat
    }

    private static let width: CGFloat = 600
    private static let resultsCornerRadius: CGFloat = 24
    private static let searchHeight: CGFloat = 60
    private static let rowHeight: CGFloat = 48
    private static let clipboardRowHeight: CGFloat = 52
    private static let footerHeight: CGFloat = 28
    private static let emptyCardHeight: CGFloat = 112
    private static let visibleRows = 8
    private static let cardGap: CGFloat = 12
    private static let cardInset: CGFloat = 10
    private static let shadowHorizontalInset: CGFloat = 48
    private static let shadowTopInset: CGFloat = 24
    private static let shadowBottomInset: CGFloat = 52

    private let preferences: AppPreferences
    private let clipboardPaths: ClipboardPaths
    private let iconCache = AppIconCache()
    private let thumbnailCache: ClipboardThumbnailCache
    private lazy var dragController = LauncherDragController(panel: self)
    private let searchCard = GlassCardContainer(cornerRadius: LauncherPanel.searchHeight / 2)
    private let searchField = NSTextField()
    private let searchFieldEditor = SearchFieldEditor()
    private let lens = NSImageView()
    private let table = ResultsTableView()
    private let scrollView = NSScrollView()
    private let resultsCard = GlassCardContainer(cornerRadius: LauncherPanel.resultsCornerRadius)
    private let footerBar = ClipboardFooterBar()
    private let emptyStateView = ClipboardEmptyStateView()
    private var resultsHeight: NSLayoutConstraint?
    private var footerHeight: NSLayoutConstraint?
    private lazy var clipboardMenu: NSMenu = {
        let menu = NSMenu()
        menu.delegate = self
        return menu
    }()

    private(set) var mode: PanelMode = .applications
    private(set) var clipboardAvailability: ClipboardAvailability = .disabled

    private var entries: [AppEntry] = []
    private var results: [LauncherResult] = []
    private var clipboardItems: [ClipboardItem] = []
    private var clipboardResults: [ClipboardItem] = []
    private var selectedClipboardID: Int64?
    private var pendingClipboardSelectionID: Int64?

    private(set) var currentTopCenter = NSPoint.zero
    private var barWidth = LauncherPanel.width
    private var rowLimit = LauncherPanel.visibleRows
    private var screenObserver: NSObjectProtocol?
    private var pendingHideReason: HideReason?

    /// Space-triggered image preview (docked Liquid Glass panel that never takes keyboard focus).
    private lazy var quickLook: ClipboardQuickLookController = {
        let controller = ClipboardQuickLookController(paths: clipboardPaths)
        controller.onWillShow = { [weak self] in
            self?.isShowingQuickLook = true
        }
        controller.onDidClose = { [weak self] restoreFocus in
            self?.quickLookDidClose(restoreFocus: restoreFocus)
        }
        return controller
    }()
    /// `true` while the image preview is on screen. `Esc` then closes the preview instead of
    /// the clipboard panel itself.
    private var isShowingQuickLook = false

    /// Asks the owner whether keyboard focus may be handed back to the launcher after a preview
    /// closes. Returning `false` (the user switched to another app while previewing) makes the
    /// launcher dismiss itself instead of stealing focus back.
    var canRestoreFocusAfterQuickLook: (() -> Bool)?

    var isLauncherVisible: Bool { isVisible }
    var editMenu: NSMenu?
    var onLaunch: ((AppEntry) -> Void)?
    var onOpenSettings: (() -> Void)?
    var onDidBecomeKey: ((PanelMode) -> Void)?
    var onModeChanged: ((PanelMode) -> Void)?
    var onHide: ((HideReason) -> Void)?
    var onClipboardCopy: ((ClipboardItem, Bool) -> Void)?
    var onClipboardTogglePin: ((ClipboardItem) -> Void)?
    var onClipboardDelete: ((ClipboardItem) -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init(preferences: AppPreferences, clipboardPaths: ClipboardPaths) {
        self.preferences = preferences
        self.clipboardPaths = clipboardPaths
        self.thumbnailCache = ClipboardThumbnailCache(paths: clipboardPaths)
        super.init(
            contentRect: NSRect(
                x: 0,
                y: 0,
                width: Self.width + 2 * Self.shadowHorizontalInset,
                height: Self.searchHeight + Self.shadowTopInset + Self.shadowBottomInset
            ),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isReleasedWhenClosed = false
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        isOpaque = false
        backgroundColor = .clear
        // GlassCardContainer renders per-card rounded shadows; disable window-level shadow
        // to avoid rectangular clipping artifacts around transparent borderless panels.
        hasShadow = false
        hidesOnDeactivate = false
        delegate = self
        configureContent()
        if let rootView = contentView {
            dragController.attach(to: rootView)
        }
        observeScreenChanges()
    }

    isolated deinit {
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
    }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        // Keep transparent shadow padding unconstrained so visible glass cards align flush with screen edges.
        frameRect
    }

    // MARK: - Data

    func setEntries(_ entries: [AppEntry]) {
        self.entries = entries
        guard mode == .applications, isVisible, (!searchField.stringValue.isEmpty || !results.isEmpty) else { return }
        updateApplicationResults(keepingSelection: true)
    }

    func launchCountsDidChange() {
        guard mode == .applications, isVisible, (!searchField.stringValue.isEmpty || !results.isEmpty) else { return }
        updateApplicationResults(keepingSelection: true)
    }

    func setClipboardItems(_ items: [ClipboardItem]) {
        clipboardItems = items
        guard mode == .clipboard, isVisible else { return }
        updateClipboardResults(keepingSelection: true)
    }

    func setClipboardAvailability(_ availability: ClipboardAvailability) {
        guard clipboardAvailability != availability else { return }
        clipboardAvailability = availability
        guard mode == .clipboard, isVisible else { return }
        updateClipboardResults(keepingSelection: true)
    }

    /// Invalidates every cached thumbnail (used after a full wipe).
    func clearThumbnailCache() {
        thumbnailCache.removeAll()
    }

    // MARK: - Presentation

    func show(mode requestedMode: PanelMode) {
        guard !isVisible else { return }
        if mode != requestedMode {
            mode = requestedMode
        }
        applyModeChrome()
        resetState()
        let targetScreen = ScreenGeometry.screen(containing: NSEvent.mouseLocation) ?? NSScreen.main
        let visibleFrame = targetScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 800, height: 600)
        place(at: preferences.launcherPosition.topCenter(in: visibleFrame), in: visibleFrame, snap: false)
        if mode == .clipboard {
            // Clipboard mode expands its list as soon as the panel appears (empty query = all history).
            updateClipboardResults(keepingSelection: false)
        }
        contentView?.layoutSubtreeIfNeeded()
        orderFrontRegardless()
        makeKey()
        if searchField.currentEditor() == nil {
            makeFirstResponder(searchField)
        }
    }

    func setMode(_ newMode: PanelMode) {
        guard mode != newMode else { return }
        // Leaving clipboard mode drops any selection bookkeeping aimed at the clipboard list.
        if newMode != .clipboard {
            pendingClipboardSelectionID = nil
        }
        if isShowingQuickLook {
            quickLook.close(restoreFocus: false)
        }
        mode = newMode
        applyModeChrome()
        if !searchField.stringValue.isEmpty { searchField.stringValue = "" }
        guard isVisible else { return }
        updateRowLimit()
        refreshResults(keepingSelection: false)
        onModeChanged?(mode)
    }

    func windowWillReturnFieldEditor(_ sender: NSWindow, to client: Any?) -> Any? {
        guard (client as? NSView) === searchField else { return nil }
        return searchFieldEditor
    }

    func prepareHide(reason: HideReason) {
        pendingHideReason = reason
    }

    func hide(reason: HideReason = .dismissed) {
        let effectiveReason = pendingHideReason ?? reason
        pendingHideReason = nil
        guard isVisible else { return }
        if isShowingQuickLook {
            quickLook.close(restoreFocus: false)
        }
        dragController.cancel(save: false, restoreFocus: false)
        orderOut(nil)
        makeFirstResponder(nil)
        resetState()
        onHide?(effectiveReason)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        guard isVisible else { return }
        onDidBecomeKey?(mode)
    }

    func windowDidResignKey(_ notification: Notification) {
        if !dragController.isDragging {
            hide(reason: .dismissed)
        }
    }

    func controlTextDidChange(_ notification: Notification) {
        if isVisible { refreshResults(keepingSelection: false) }
    }

    override func cancelOperation(_ sender: Any?) {
        if isShowingQuickLook {
            closeQuickLook()
            return
        }
        hide(reason: .dismissed)
    }

    override func sendEvent(_ event: NSEvent) {
        if handleQuickLookToggle(event) {
            return
        }
        if isOpenSettingsShortcut(event) {
            onOpenSettings?()
            return
        }
        if handleModeShortcut(event) {
            return
        }
        if handleClipboardShortcut(event) {
            return
        }
        super.sendEvent(event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // Forward only the Edit submenu so ⌘A/C/V/X/Z work across all keyboard layouts
        // without accidentally triggering ⌘Q/⌘W on the non-activating launcher panel.
        if editMenu?.performKeyEquivalent(with: event) == true {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    private var hasMarkedText: Bool {
        (searchField.currentEditor() as? NSTextView)?.hasMarkedText() ?? false
    }

    private func isOpenSettingsShortcut(_ event: NSEvent) -> Bool {
        guard isVisible, event.type == .keyDown else { return false }
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        guard modifiers == .command else { return false }
        let chars = event.charactersIgnoringModifiers
        return chars == "," || chars == "，"
    }

    /// `⌘1` → applications, `⌘2` → clipboard. Never truncates an active IME composition.
    ///
    /// With the clipboard master switch off, `⌘2` is ignored outright (the event is swallowed so
    /// it cannot leak into the search field): the panel never switches into an empty, disabled
    /// clipboard list.
    private func handleModeShortcut(_ event: NSEvent) -> Bool {
        guard isVisible, event.type == .keyDown, !hasMarkedText else { return false }
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        guard modifiers == .command else { return false }
        switch event.keyCode {
        case 18: // kVK_ANSI_1
            setMode(.applications)
            return true
        case 19: // kVK_ANSI_2
            guard clipboardAvailability != .disabled else { return true }
            setMode(.clipboard)
            return true
        default:
            return false
        }
    }

    /// `⌘⇧P` pin / unpin, `⌘⇧⌫` delete the selected record (clipboard mode only).
    private func handleClipboardShortcut(_ event: NSEvent) -> Bool {
        guard isVisible, mode == .clipboard, event.type == .keyDown, !hasMarkedText else { return false }
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        guard modifiers == [.command, .shift] else { return false }
        switch event.keyCode {
        case 35: // kVK_ANSI_P
            togglePinForSelection()
            return true
        case 51, 117: // delete / forward delete
            deleteSelectionAndSelectNext()
            return true
        default:
            return false
        }
    }

    // MARK: - Image preview (Space)

    /// Space opens / closes the image preview under one strictly defined condition:
    /// `mode == .clipboard` + empty search field + no IME marked text + selected record is an
    /// image + no modifiers. In every other situation Space stays an ordinary search character.
    private func handleQuickLookToggle(_ event: NSEvent) -> Bool {
        guard isVisible, event.type == .keyDown, event.keyCode == 49, !hasMarkedText else { return false }
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        guard modifiers.isEmpty else { return false }

        if isShowingQuickLook {
            // Swallow auto-repeats while the preview is open; a fresh Space closes it.
            if !event.isARepeat {
                closeQuickLook()
            }
            return true
        }
        guard mode == .clipboard, searchField.stringValue.isEmpty else { return false }
        let row = table.selectedRow
        guard clipboardResults.indices.contains(row) else { return false }
        let item = clipboardResults[row]
        guard item.kind == .image else { return false }
        quickLook.present(item: item, in: self, visibleFrame: activeVisibleFrame)
        return true
    }

    /// Closes the image preview (if any). The clipboard panel itself keeps focus and stays up.
    private func closeQuickLook() {
        guard isShowingQuickLook else { return }
        quickLook.close(restoreFocus: true)
    }

    private func quickLookDidClose(restoreFocus: Bool) {
        isShowingQuickLook = false
        guard restoreFocus, isVisible else { return }
        if canRestoreFocusAfterQuickLook?() == false {
            // The user moved to another app while the preview was open: dismiss instead of
            // yanking keyboard focus back.
            hide(reason: .dismissed)
            return
        }
        if !isKeyWindow {
            makeKey()
        }
        makeFirstResponder(searchField)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard !textView.hasMarkedText() else { return false }
        switch NSStringFromSelector(commandSelector) {
        case "cancelOperation:":
            // Esc closes an open image preview first; the clipboard panel stays up.
            if isShowingQuickLook {
                closeQuickLook()
                return true
            }
            hide(reason: .dismissed)
        case "moveDown:", "insertTab:":
            moveSelection(by: 1)
        case "moveUp:", "insertBacktab:":
            moveSelection(by: -1)
        case "insertNewline:", "insertNewlineIgnoringFieldEditor:":
            switch mode {
            case .applications:
                activateSelection()
            case .clipboard:
                let shiftHeld = NSApp.currentEvent?.modifierFlags.contains(.shift) ?? false
                activateClipboardSelection(format: shiftHeld ? .originalFormat : .plainText)
            }
        default:
            return false
        }
        return true
    }

    // MARK: - Table data source / delegate

    func numberOfRows(in tableView: NSTableView) -> Int {
        switch mode {
        case .applications: results.count
        case .clipboard: clipboardResults.count
        }
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let rowView: ResultRowView
        if let reused = tableView.makeView(withIdentifier: ResultRowView.reuseIdentifier, owner: self) as? ResultRowView {
            rowView = reused
        } else {
            rowView = ResultRowView()
            rowView.identifier = ResultRowView.reuseIdentifier
        }
        rowView.showsBottomDivider = mode == .clipboard && isLastPinnedRow(row)
        return rowView
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        switch mode {
        case .applications:
            let cell = tableView.makeView(withIdentifier: AppResultCell.reuseIdentifier, owner: self) as? AppResultCell
                ?? AppResultCell()
            cell.identifier = AppResultCell.reuseIdentifier
            switch results[row] {
            case let .calculation(expression, value):
                cell.configure(
                    title: "= \(value)",
                    subtitle: expression,
                    subtitleSuffix: L10n.Launcher.calculationCopySuffix(),
                    icon: AppResultCell.calculatorIcon
                )
            case let .application(entry):
                let subtitle = entry.fileName == entry.displayName ? nil : entry.fileName
                let scale = screen?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
                let cached = iconCache.cachedIcon(forPath: entry.path, scale: scale)
                cell.configure(
                    title: entry.displayName,
                    subtitle: subtitle,
                    icon: cached ?? AppResultCell.placeholderIcon,
                    representedPath: entry.path
                )
                if cached == nil {
                    let path = entry.path
                    iconCache.loadIcon(forPath: path, scale: scale) { [weak cell] loaded in
                        cell?.updateIcon(loaded, forPath: path)
                    }
                }
            }
            cell.setSelected(row == tableView.selectedRow)
            return cell
        case .clipboard:
            guard clipboardResults.indices.contains(row) else { return nil }
            let cell = tableView.makeView(withIdentifier: ClipboardResultCell.reuseIdentifier, owner: self) as? ClipboardResultCell
                ?? ClipboardResultCell()
            cell.identifier = ClipboardResultCell.reuseIdentifier
            let item = clipboardResults[row]
            let provider = ClipboardSourceIconProvider.shared
            let scale = screen?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
            cell.configure(
                item: item,
                hex: item.detectedHexColor,
                sourceName: provider.displayName(forBundleID: item.sourceBundleID),
                sourceIcon: provider.icon(forBundleID: item.sourceBundleID),
                thumbnailCache: thumbnailCache,
                scale: scale
            )
            cell.setSelected(row == tableView.selectedRow)
            return cell
        }
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard mode == .clipboard else { return }
        let row = table.selectedRow
        if clipboardResults.indices.contains(row) {
            selectedClipboardID = clipboardResults[row].id
        }
        updateFooter()
        if isShowingQuickLook {
            // The preview follows the selection: image rows switch the image, text rows close it.
            quickLook.selectionDidChange(
                to: clipboardResults.indices.contains(row) ? clipboardResults[row] : nil,
                in: self,
                visibleFrame: activeVisibleFrame
            )
        }
    }

    // MARK: - Context menu

    /// Right-click menu. Every item carries `representedObject = item.id` (never the row index):
    /// the menu is asynchronous, and an auto-refresh arriving before the action fires would
    /// otherwise delete / pin the wrong record after the list reorders.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard mode == .clipboard, clipboardResults.indices.contains(table.clickedRow) else { return }
        let item = clipboardResults[table.clickedRow]
        let represented = NSNumber(value: item.id)

        let paste = NSMenuItem(
            title: L10n.Clipboard.pasteMenuAction(),
            action: #selector(contextPaste(_:)),
            keyEquivalent: ""
        )
        paste.target = self
        paste.representedObject = represented
        menu.addItem(paste)

        if item.kind == .text, item.richTextData != nil {
            let originalFormat = NSMenuItem(
                title: L10n.Clipboard.pasteOriginalFormatMenuAction(),
                action: #selector(contextPasteOriginalFormat(_:)),
                keyEquivalent: ""
            )
            originalFormat.target = self
            originalFormat.representedObject = represented
            menu.addItem(originalFormat)
        }

        menu.addItem(.separator())

        let pin = NSMenuItem(
            title: L10n.Clipboard.pinMenuAction(isPinned: item.isPinned),
            action: #selector(contextTogglePin(_:)),
            keyEquivalent: ""
        )
        pin.target = self
        pin.representedObject = represented
        menu.addItem(pin)

        let remove = NSMenuItem(
            title: L10n.Clipboard.deleteMenuAction(),
            action: #selector(contextDelete(_:)),
            keyEquivalent: ""
        )
        remove.target = self
        remove.representedObject = represented
        menu.addItem(remove)
    }

    /// Resolves a menu item's `representedObject` ID against the **current** results.
    private func clipboardItem(for sender: NSMenuItem) -> (index: Int, item: ClipboardItem)? {
        guard let number = sender.representedObject as? NSNumber else { return nil }
        let id = number.int64Value
        guard let index = clipboardResults.firstIndex(where: { $0.id == id }) else { return nil }
        return (index, clipboardResults[index])
    }

    @objc private func contextPaste(_ sender: NSMenuItem) {
        guard let match = clipboardItem(for: sender) else { return }
        copyClipboardItem(match.item, format: .plainText)
    }

    @objc private func contextPasteOriginalFormat(_ sender: NSMenuItem) {
        guard let match = clipboardItem(for: sender) else { return }
        copyClipboardItem(match.item, format: .originalFormat)
    }

    @objc private func contextTogglePin(_ sender: NSMenuItem) {
        guard let match = clipboardItem(for: sender) else { return }
        pendingClipboardSelectionID = match.item.id
        onClipboardTogglePin?(match.item)
    }

    @objc private func contextDelete(_ sender: NSMenuItem) {
        guard let match = clipboardItem(for: sender) else { return }
        deleteClipboardItem(at: match.index)
    }

    // MARK: - Geometry

    func canBeginDrag(atWindowLocation location: NSPoint) -> Bool {
        let inSearch = searchCard.bounds.contains(searchCard.convert(location, from: nil))
        guard inSearch else { return false }
        return searchField.stringValue.isEmpty
            || !searchField.bounds.contains(searchField.convert(location, from: nil))
    }

    func commitPosition(_ position: LauncherPosition) {
        preferences.launcherPosition = position
    }

    func restoreFocusAfterDrag() {
        guard isVisible else { return }
        if !isKeyWindow { makeKey() }
        makeFirstResponder(searchField)
    }

    static func barWidth(in visibleFrame: NSRect) -> CGFloat {
        min(width, max(1, visibleFrame.width - 32))
    }

    @discardableResult
    func place(at proposed: NSPoint, in visibleFrame: NSRect, snap: Bool) -> LauncherPosition.Placement {
        barWidth = Self.barWidth(in: visibleFrame)
        let overhead = cardOverhead
        let rowHeight = currentRowHeight
        let minimumHeight = visibleFrame.height >= overhead + rowHeight
            ? overhead + rowHeight : Self.searchHeight
        let placement = LauncherPosition.place(
            proposed, in: visibleFrame, barWidth: barWidth, minimumHeight: minimumHeight, snap: snap
        )
        currentTopCenter = placement.topCenter
        let rowSpace = currentTopCenter.y - visibleFrame.minY - overhead
        rowLimit = max(0, min(Self.visibleRows, Int(rowSpace / rowHeight)))
        updateFrame()
        return placement
    }

    /// Vertical space consumed by everything except the result rows.
    private var cardOverhead: CGFloat {
        Self.searchHeight + Self.cardGap
            + (mode == .clipboard ? Self.cardInset + Self.footerHeight : 2 * Self.cardInset)
    }

    private var currentRowHeight: CGFloat {
        mode == .clipboard ? Self.clipboardRowHeight : Self.rowHeight
    }

    private func updateRowLimit() {
        let rowSpace = currentTopCenter.y - activeVisibleFrame.minY - cardOverhead
        rowLimit = max(0, min(Self.visibleRows, Int(rowSpace / currentRowHeight)))
    }

    /// The visible frame of the screen the launcher currently lives on. Single source of truth for
    /// row-limit math and the image preview, so both always agree on the same screen.
    private var activeVisibleFrame: NSRect {
        (screen ?? ScreenGeometry.screen(containing: currentTopCenter) ?? NSScreen.main)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 800, height: 600)
    }

    @objc private func selectClickedResult() {
        guard mode == .applications, results.indices.contains(table.clickedRow), searchField.currentEditor() == nil else {
            return
        }
        makeFirstResponder(searchField)
    }

    @objc private func activateClickedResult() {
        let clickedRow = table.clickedRow
        guard rowLimit > 0 else { return }
        switch mode {
        case .applications:
            guard results.indices.contains(clickedRow) else { return }
            activateResult(results[clickedRow])
        case .clipboard:
            guard clipboardResults.indices.contains(clickedRow) else { return }
            copyClipboardItem(clipboardResults[clickedRow], format: .plainText)
        }
    }

    private func activateSelection() {
        guard rowLimit > 0, results.indices.contains(table.selectedRow) else { return }
        activateResult(results[table.selectedRow])
    }

    private func activateResult(_ result: LauncherResult) {
        switch result {
        case let .calculation(_, value):
            hide(reason: .dismissed)
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(value, forType: .string)
        case let .application(entry):
            hide(reason: .launchedApplication)
            onLaunch?(entry)
        }
    }

    // MARK: - Clipboard actions

    private func activateClipboardSelection(format: ClipboardFormatChoice) {
        guard rowLimit > 0, clipboardResults.indices.contains(table.selectedRow) else { return }
        copyClipboardItem(clipboardResults[table.selectedRow], format: format)
    }

    /// Writes the record back to the system pasteboard (the coordinator marks the resulting
    /// `changeCount` as Loupe's own write so the monitor never re-captures it) and hides.
    ///
    /// Return always writes plain text (images are written as PNG); the original rich format is
    /// only kept when the user asks for it (`⇧↵` or the context menu) **and** the record carries
    /// rich text.
    private func copyClipboardItem(_ item: ClipboardItem, format: ClipboardFormatChoice) {
        let plainTextOnly: Bool
        switch format {
        case .plainText:
            plainTextOnly = true
        case .originalFormat:
            plainTextOnly = item.kind != .text || item.richTextData == nil
        }
        pendingClipboardSelectionID = nil
        onClipboardCopy?(item, plainTextOnly)
        hide(reason: .dismissed)
    }

    private func togglePinForSelection() {
        guard clipboardResults.indices.contains(table.selectedRow) else { return }
        let item = clipboardResults[table.selectedRow]
        // Keep the selection on the same record after it re-sorts into / out of the pinned region.
        pendingClipboardSelectionID = item.id
        onClipboardTogglePin?(item)
    }

    private func deleteSelectionAndSelectNext() {
        deleteClipboardItem(at: table.selectedRow)
    }

    private func deleteClipboardItem(at row: Int) {
        guard clipboardResults.indices.contains(row) else { return }
        if isShowingQuickLook {
            quickLook.close(restoreFocus: false)
        }
        let item = clipboardResults[row]
        let nextID: Int64? = clipboardResults.indices.contains(row + 1) ? clipboardResults[row + 1].id : nil
        let previousID: Int64? = row > 0 && clipboardResults.indices.contains(row - 1)
            ? clipboardResults[row - 1].id : nil
        pendingClipboardSelectionID = nextID ?? previousID
        onClipboardDelete?(item)
    }

    // MARK: - State

    private func resetState() {
        if !searchField.stringValue.isEmpty { searchField.stringValue = "" }
        results = []
        clipboardResults = []
        selectedClipboardID = nil
        pendingClipboardSelectionID = nil
        table.reloadData()
        resultsCard.isHidden = true
        emptyStateView.isHidden = true
    }

    private func refreshResults(keepingSelection: Bool) {
        switch mode {
        case .applications:
            updateApplicationResults(keepingSelection: keepingSelection)
        case .clipboard:
            updateClipboardResults(keepingSelection: keepingSelection)
        }
    }

    private func updateApplicationResults(keepingSelection: Bool = false) {
        let previousSelection = keepingSelection && results.indices.contains(table.selectedRow)
            ? results[table.selectedRow]
            : nil
        let snapshot = LauncherSearchModel.build(
            query: searchField.stringValue,
            entries: entries,
            launchCounts: preferences.launchCounts,
            previousSelection: previousSelection,
            visibleRowLimit: rowLimit
        )
        results = snapshot.results
        table.reloadData()
        updateFrame()
        if let selected = snapshot.selectedRow {
            selectRow(selected)
        } else {
            table.deselectAll(nil)
        }
    }

    private func updateClipboardResults(keepingSelection: Bool = true) {
        let previousID: Int64? = pendingClipboardSelectionID
            ?? (keepingSelection ? selectedClipboardID : nil)
        pendingClipboardSelectionID = nil
        let snapshot = ClipboardSearchModel.build(
            query: searchField.stringValue,
            items: clipboardItems,
            previousSelectionID: previousID,
            visibleRowLimit: rowLimit
        )
        clipboardResults = snapshot.results
        table.reloadData()
        updateFrame()
        if let selected = snapshot.selectedRow {
            selectedClipboardID = clipboardResults[selected].id
            selectRow(selected)
        } else {
            selectedClipboardID = nil
            table.deselectAll(nil)
        }
        updateFooter()
    }

    private func moveSelection(by offset: Int) {
        let count = mode == .clipboard ? clipboardResults.count : results.count
        guard let next = LauncherSearchModel.nextSelection(
            current: table.selectedRow >= 0 ? table.selectedRow : nil,
            offset: offset,
            count: count,
            visibleRowLimit: rowLimit
        ) else { return }
        selectRow(next)
    }

    private func selectRow(_ row: Int) {
        table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        table.scrollRowToVisible(row)
    }

    private func isLastPinnedRow(_ row: Int) -> Bool {
        guard clipboardResults.indices.contains(row), clipboardResults[row].isPinned else { return false }
        let next = row + 1
        return !clipboardResults.indices.contains(next) || !clipboardResults[next].isPinned
    }

    private func updateFooter() {
        guard mode == .clipboard else { return }
        let isImageRow = clipboardResults.indices.contains(table.selectedRow)
            && clipboardResults[table.selectedRow].kind == .image
        footerBar.update(
            shown: clipboardResults.count,
            limit: ClipboardPolicy.maxHistoryCount,
            isImageRow: isImageRow
        )
    }

    private struct CardMetrics {
        let cardHeight: CGFloat
        let showsCard: Bool
        let showsEmptyState: Bool
    }

    private func computeMetrics() -> CardMetrics {
        switch mode {
        case .applications:
            let visibleRows = min(results.count, rowLimit)
            return CardMetrics(
                cardHeight: CGFloat(visibleRows) * Self.rowHeight + 2 * Self.cardInset,
                showsCard: visibleRows > 0,
                showsEmptyState: false
            )
        case .clipboard:
            let visibleRows = min(clipboardResults.count, rowLimit)
            guard visibleRows > 0 else {
                return CardMetrics(cardHeight: Self.emptyCardHeight, showsCard: true, showsEmptyState: true)
            }
            let cardHeight = CGFloat(visibleRows) * Self.clipboardRowHeight + Self.cardInset + Self.footerHeight
            return CardMetrics(cardHeight: cardHeight, showsCard: true, showsEmptyState: false)
        }
    }

    private func updateFrame() {
        let metrics = computeMetrics()
        let showsCard = metrics.showsCard
        resultsCard.isHidden = !showsCard
        emptyStateView.isHidden = !metrics.showsEmptyState
        scrollView.isHidden = metrics.showsEmptyState
        let showsFooter = mode == .clipboard && !metrics.showsEmptyState
        footerBar.isHidden = !showsFooter
        // When the footer is hidden the bar still occupies `cardInset` so the scroll view keeps
        // a 10pt bottom inset inside the card (otherwise a 9th app row peeks out half-clipped).
        footerHeight?.constant = showsFooter ? Self.footerHeight : Self.cardInset
        if showsCard {
            resultsHeight?.constant = metrics.cardHeight
        }
        if metrics.showsEmptyState {
            updateEmptyState()
        }
        let contentHeight = Self.searchHeight + (showsCard ? Self.cardGap + metrics.cardHeight : 0)
        let frame = NSRect(
            x: currentTopCenter.x - barWidth / 2 - Self.shadowHorizontalInset,
            y: currentTopCenter.y - contentHeight - Self.shadowBottomInset,
            width: barWidth + 2 * Self.shadowHorizontalInset,
            height: contentHeight + Self.shadowTopInset + Self.shadowBottomInset
        )
        if frame != self.frame {
            setFrame(frame, display: isVisible)
        }
        table.sizeLastColumnToFit()
    }

    private func updateEmptyState() {
        if clipboardAvailability == .disabled {
            emptyStateView.configure(
                title: L10n.Clipboard.disabledTitle(),
                subtitle: L10n.Clipboard.disabledSubtitle()
            )
        } else if !searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            emptyStateView.configure(
                title: L10n.Clipboard.noMatchTitle(),
                subtitle: L10n.Clipboard.noMatchSubtitle()
            )
        } else {
            emptyStateView.configure(
                title: L10n.Clipboard.emptyTitle(),
                subtitle: L10n.Clipboard.emptySubtitle()
            )
        }
    }

    private func applyModeChrome() {
        switch mode {
        case .applications:
            lens.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 21, weight: .regular))
            searchField.placeholderString = L10n.Launcher.searchPlaceholder()
            searchField.setAccessibilityLabel(L10n.Launcher.searchAccessibilityLabel())
            table.setAccessibilityLabel(L10n.Launcher.resultsAccessibilityLabel())
            table.menu = nil
        case .clipboard:
            lens.image = NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 20, weight: .regular))
            searchField.placeholderString = L10n.Clipboard.searchPlaceholder()
            searchField.setAccessibilityLabel(L10n.Clipboard.searchAccessibilityLabel())
            table.setAccessibilityLabel(L10n.Clipboard.resultsAccessibilityLabel())
            table.menu = clipboardMenu
        }
        table.rowHeight = currentRowHeight
    }

    private func observeScreenChanges() {
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isVisible else { return }
                self.dragController.cancel(save: false, restoreFocus: false)
                let targetScreen = self.screen ?? ScreenGeometry.screen(containing: self.currentTopCenter) ?? NSScreen.main
                guard let visibleFrame = targetScreen?.visibleFrame else { return }
                self.place(at: self.preferences.launcherPosition.topCenter(in: visibleFrame), in: visibleFrame, snap: false)
            }
        }
    }

    private func configureContent() {
        let rootView = NSView()
        contentView = rootView

        let searchRow = NSView()
        searchCard.glassView.contentView = searchRow

        lens.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 21, weight: .regular))
        lens.contentTintColor = .secondaryLabelColor
        lens.imageScaling = .scaleProportionallyDown

        searchField.setAccessibilityLabel(L10n.Launcher.searchAccessibilityLabel())
        searchField.font = NSFont.systemFont(ofSize: 23, weight: .regular)
        searchField.placeholderString = L10n.Launcher.searchPlaceholder()
        searchField.textColor = .labelColor
        searchField.contentType = nil
        searchField.allowsWritingTools = false
        searchField.allowsWritingToolsAffordance = false
        searchField.focusRingType = .none
        searchField.isBordered = false
        searchField.isBezeled = false
        searchField.drawsBackground = false
        searchField.usesSingleLineMode = true
        searchField.delegate = self

        resultsCard.isHidden = true
        let resultsContent = NSView()
        resultsCard.glassView.contentView = resultsContent

        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.wantsLayer = true
        scrollView.layer?.cornerRadius = Self.resultsCornerRadius - Self.cardInset
        scrollView.layer?.cornerCurve = .continuous
        scrollView.layer?.masksToBounds = true
        scrollView.documentView = table

        table.backgroundColor = .clear
        table.headerView = nil
        table.rowHeight = Self.rowHeight
        table.intercellSpacing = .zero
        table.style = .plain
        table.allowsEmptySelection = false
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(selectClickedResult)
        table.doubleAction = #selector(activateClickedResult)
        table.setAccessibilityLabel(L10n.Launcher.resultsAccessibilityLabel())

        let initialTableWidth = Self.width - 2 * Self.cardInset
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("app"))
        column.minWidth = 100
        column.width = initialTableWidth
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.autoresizingMask = [.width]

        for view in [searchCard, resultsCard] {
            view.translatesAutoresizingMaskIntoConstraints = false
            rootView.addSubview(view)
        }
        for view in [lens, searchField] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            searchRow.addSubview(view)
        }
        footerBar.isHidden = true
        emptyStateView.isHidden = true
        for view in [scrollView, footerBar, emptyStateView] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            resultsContent.addSubview(view)
        }
        let cardHeight = resultsCard.heightAnchor.constraint(equalToConstant: Self.rowHeight + 2 * Self.cardInset)
        resultsHeight = cardHeight
        let footerHeightConstraint = footerBar.heightAnchor.constraint(equalToConstant: 0)
        footerHeight = footerHeightConstraint
        let searchTrailingConstraint = searchField.trailingAnchor.constraint(equalTo: searchRow.trailingAnchor, constant: -20)

        NSLayoutConstraint.activate([
            searchCard.topAnchor.constraint(equalTo: rootView.topAnchor, constant: Self.shadowTopInset),
            searchCard.leadingAnchor.constraint(equalTo: rootView.leadingAnchor, constant: Self.shadowHorizontalInset),
            searchCard.trailingAnchor.constraint(equalTo: rootView.trailingAnchor, constant: -Self.shadowHorizontalInset),
            searchCard.heightAnchor.constraint(equalToConstant: Self.searchHeight),
            lens.leadingAnchor.constraint(equalTo: searchRow.leadingAnchor, constant: 20),
            lens.centerYAnchor.constraint(equalTo: searchRow.centerYAnchor),
            lens.widthAnchor.constraint(equalToConstant: 22),
            lens.heightAnchor.constraint(equalToConstant: 22),
            searchField.leadingAnchor.constraint(equalTo: lens.trailingAnchor, constant: 10),
            searchTrailingConstraint,
            searchField.centerYAnchor.constraint(equalTo: searchRow.centerYAnchor, constant: -0.5),
            resultsCard.topAnchor.constraint(equalTo: searchCard.bottomAnchor, constant: Self.cardGap),
            resultsCard.leadingAnchor.constraint(equalTo: searchCard.leadingAnchor),
            resultsCard.trailingAnchor.constraint(equalTo: searchCard.trailingAnchor),
            cardHeight,
            scrollView.topAnchor.constraint(equalTo: resultsContent.topAnchor, constant: Self.cardInset),
            scrollView.leadingAnchor.constraint(equalTo: resultsContent.leadingAnchor, constant: Self.cardInset),
            scrollView.trailingAnchor.constraint(equalTo: resultsContent.trailingAnchor, constant: -Self.cardInset),
            scrollView.bottomAnchor.constraint(equalTo: footerBar.topAnchor),
            footerBar.leadingAnchor.constraint(equalTo: resultsContent.leadingAnchor),
            footerBar.trailingAnchor.constraint(equalTo: resultsContent.trailingAnchor),
            footerBar.bottomAnchor.constraint(equalTo: resultsContent.bottomAnchor),
            footerHeightConstraint,
            emptyStateView.centerXAnchor.constraint(equalTo: resultsContent.centerXAnchor),
            emptyStateView.centerYAnchor.constraint(equalTo: resultsContent.centerYAnchor),
            emptyStateView.widthAnchor.constraint(equalToConstant: Self.width - 2 * Self.cardInset),
            emptyStateView.heightAnchor.constraint(equalToConstant: Self.emptyCardHeight - Self.cardInset)
        ])
    }
}
