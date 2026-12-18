import AppKit
import LoupeCore

@MainActor
final class LauncherPanel: NSPanel, NSWindowDelegate, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    enum HideReason {
        case dismissed
        case launchedApplication
    }

    private static let width: CGFloat = 600
    private static let resultsCornerRadius: CGFloat = 24
    private static let searchHeight: CGFloat = 60
    private static let rowHeight: CGFloat = 48
    private static let visibleRows = 8
    private static let cardGap: CGFloat = 12
    private static let cardInset: CGFloat = 10
    private static let shadowHorizontalInset: CGFloat = 32
    private static let shadowTopInset: CGFloat = 22
    private static let shadowBottomInset: CGFloat = 36

    private let preferences: AppPreferences
    private let iconCache = AppIconCache()
    private lazy var dragController = LauncherDragController(panel: self)
    private let searchCard = GlassCardContainer(cornerRadius: LauncherPanel.searchHeight / 2)
    private let searchField = NSTextField()
    private let searchFieldEditor = SearchFieldEditor()
    private let table = ResultsTableView()
    private let scrollView = NSScrollView()
    private let resultsCard = GlassCardContainer(cornerRadius: LauncherPanel.resultsCornerRadius)
    private var resultsHeight: NSLayoutConstraint?
    private var lastBackingScale: CGFloat = 2
    private var entries: [AppEntry] = []
    private var results: [LauncherResult] = []
    private(set) var currentTopCenter = NSPoint.zero
    private var barWidth = LauncherPanel.width
    private var rowLimit = LauncherPanel.visibleRows
    private var screenObserver: NSObjectProtocol?

    var isLauncherVisible: Bool { isVisible }
    var onLaunch: ((AppEntry) -> Void)?
    var onOpenSettings: (() -> Void)?
    var onDidBecomeKey: (() -> Void)?
    var onHide: ((HideReason) -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init(preferences: AppPreferences) {
        self.preferences = preferences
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

    func setEntries(_ entries: [AppEntry]) {
        self.entries = entries
        if isVisible, (!searchField.stringValue.isEmpty || !results.isEmpty) {
            updateResults(keepingSelection: true)
        }
    }

    func launchCountsDidChange() {
        if isVisible, (!searchField.stringValue.isEmpty || !results.isEmpty) {
            updateResults(keepingSelection: true)
        }
    }

    func show() {
        guard !isVisible else { return }
        resetState()
        let targetScreen = ScreenGeometry.screen(containing: NSEvent.mouseLocation) ?? NSScreen.main
        let visibleFrame = targetScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 800, height: 600)
        place(at: preferences.launcherPosition.topCenter(in: visibleFrame), in: visibleFrame, snap: false)
        contentView?.layoutSubtreeIfNeeded()
        orderFrontRegardless()
        makeKey()
        if searchField.currentEditor() == nil {
            makeFirstResponder(searchField)
        }
    }

    func windowWillReturnFieldEditor(_ sender: NSWindow, to client: Any?) -> Any? {
        guard (client as? NSView) === searchField else { return nil }
        return searchFieldEditor
    }

    func hide(reason: HideReason = .dismissed) {
        guard isVisible else { return }
        dragController.cancel(save: false)
        orderOut(nil)
        makeFirstResponder(nil)
        resetState()
        onHide?(reason)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        guard isVisible else { return }
        onDidBecomeKey?()
    }

    func windowDidResignKey(_ notification: Notification) {
        if !dragController.isDragging {
            hide(reason: .dismissed)
        }
    }

    func controlTextDidChange(_ notification: Notification) {
        if isVisible { updateResults() }
    }

    override func cancelOperation(_ sender: Any?) {
        hide(reason: .dismissed)
    }

    override func sendEvent(_ event: NSEvent) {
        if isOpenSettingsShortcut(event) {
            onOpenSettings?()
            return
        }
        super.sendEvent(event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if NSApp.mainMenu?.performKeyEquivalent(with: event) == true { return true }
        return super.performKeyEquivalent(with: event)
    }

    private func isOpenSettingsShortcut(_ event: NSEvent) -> Bool {
        guard isVisible, event.type == .keyDown else { return false }
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        guard modifiers == .command else { return false }
        let chars = event.charactersIgnoringModifiers
        return chars == "," || chars == "，"
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard !textView.hasMarkedText() else { return false }
        switch NSStringFromSelector(commandSelector) {
        case "cancelOperation:":
            hide(reason: .dismissed)
        case "moveDown:", "insertTab:":
            moveSelection(by: 1)
        case "moveUp:", "insertBacktab:":
            moveSelection(by: -1)
        case "insertNewline:", "insertNewlineIgnoringFieldEditor:":
            activateSelection()
        default:
            return false
        }
        return true
    }

    func numberOfRows(in tableView: NSTableView) -> Int { results.count }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        if let reused = tableView.makeView(withIdentifier: ResultRowView.reuseIdentifier, owner: self) as? ResultRowView {
            return reused
        }
        let rowView = ResultRowView()
        rowView.identifier = ResultRowView.reuseIdentifier
        return rowView
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let cell = tableView.makeView(withIdentifier: AppResultCell.reuseIdentifier, owner: self) as? AppResultCell
            ?? AppResultCell()
        cell.identifier = AppResultCell.reuseIdentifier
        switch results[row] {
        case let .calculation(expression, value):
            cell.configure(
                title: "= \(value)",
                subtitle: L10n.Launcher.calculationSubtitle(expression: expression),
                icon: AppResultCell.calculatorIcon
            )
        case let .application(entry):
            let subtitle = entry.fileName == entry.displayName ? nil : entry.fileName
            let cached = iconCache.cachedIcon(forPath: entry.path)
            cell.configure(
                title: entry.displayName,
                subtitle: subtitle,
                icon: cached ?? AppResultCell.placeholderIcon,
                representedPath: entry.path
            )
            if cached == nil {
                let path = entry.path
                let scale = screen?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
                iconCache.loadIcon(forPath: path, scale: scale) { [weak cell] loaded in
                    cell?.updateIcon(loaded, forPath: path)
                }
            }
        }
        cell.setSelected(row == tableView.selectedRow)
        return cell
    }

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
        let cardOverhead = Self.searchHeight + Self.cardGap + 2 * Self.cardInset
        let minimumHeight = visibleFrame.height >= cardOverhead + Self.rowHeight
            ? cardOverhead + Self.rowHeight : Self.searchHeight
        let placement = LauncherPosition.place(
            proposed, in: visibleFrame, barWidth: barWidth, minimumHeight: minimumHeight, snap: snap
        )
        currentTopCenter = placement.topCenter
        let rowSpace = currentTopCenter.y - visibleFrame.minY - cardOverhead
        rowLimit = max(0, min(Self.visibleRows, Int(rowSpace / Self.rowHeight)))
        updateFrame()
        return placement
    }

    @objc private func selectClickedResult() {
        guard results.indices.contains(table.clickedRow), searchField.currentEditor() == nil else { return }
        makeFirstResponder(searchField)
    }

    @objc private func activateClickedResult() {
        let clickedRow = table.clickedRow
        guard rowLimit > 0, results.indices.contains(clickedRow) else { return }
        activateResult(results[clickedRow])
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

    private func resetState() {
        if !searchField.stringValue.isEmpty { searchField.stringValue = "" }
        if !results.isEmpty {
            results = []
            table.reloadData()
        }
        resultsCard.isHidden = true
    }

    private func updateResults(keepingSelection: Bool = false) {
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

    private func moveSelection(by offset: Int) {
        guard let next = LauncherSearchModel.nextSelection(
            current: table.selectedRow >= 0 ? table.selectedRow : nil,
            offset: offset,
            count: results.count,
            visibleRowLimit: rowLimit
        ) else { return }
        selectRow(next)
    }

    private func selectRow(_ row: Int) {
        table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        table.scrollRowToVisible(row)
    }

    private func updateFrame() {
        let visibleRows = min(results.count, rowLimit)
        let cardHeight = CGFloat(visibleRows) * Self.rowHeight + 2 * Self.cardInset
        let showsResults = visibleRows > 0
        resultsCard.isHidden = !showsResults
        if showsResults { resultsHeight?.constant = cardHeight }
        let contentHeight = Self.searchHeight + (showsResults ? Self.cardGap + cardHeight : 0)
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

    private func observeScreenChanges() {
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let scale = self.screen?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
                if abs(scale - self.lastBackingScale) > 0.1 {
                    self.lastBackingScale = scale
                    self.iconCache.removeAll()
                }
                guard self.isVisible else { return }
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

        let lens = NSImageView()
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
        for view in [lens, searchField] {
            view.translatesAutoresizingMaskIntoConstraints = false
            searchRow.addSubview(view)
        }
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        resultsContent.addSubview(scrollView)
        let cardHeight = resultsCard.heightAnchor.constraint(equalToConstant: Self.rowHeight + 2 * Self.cardInset)
        resultsHeight = cardHeight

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
            searchField.trailingAnchor.constraint(equalTo: searchRow.trailingAnchor, constant: -20),
            searchField.centerYAnchor.constraint(equalTo: searchRow.centerYAnchor, constant: -0.5),
            resultsCard.topAnchor.constraint(equalTo: searchCard.bottomAnchor, constant: Self.cardGap),
            resultsCard.leadingAnchor.constraint(equalTo: searchCard.leadingAnchor),
            resultsCard.trailingAnchor.constraint(equalTo: searchCard.trailingAnchor),
            cardHeight,
            scrollView.topAnchor.constraint(equalTo: resultsContent.topAnchor, constant: Self.cardInset),
            scrollView.leadingAnchor.constraint(equalTo: resultsContent.leadingAnchor, constant: Self.cardInset),
            scrollView.trailingAnchor.constraint(equalTo: resultsContent.trailingAnchor, constant: -Self.cardInset),
            scrollView.bottomAnchor.constraint(equalTo: resultsContent.bottomAnchor, constant: -Self.cardInset)
        ])
    }
}
