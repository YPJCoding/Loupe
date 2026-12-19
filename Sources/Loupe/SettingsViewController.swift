import AppKit
import LoupeCore
import ServiceManagement

@MainActor
final class SettingsViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    private enum ProjectLinks {
        static let authorProfile = URL(string: "https://github.com/YPJCoding")!
        static let repository = URL(string: "https://github.com/YPJCoding/Loupe")!
    }

    private let preferences: AppPreferences
    private let hotKeys: HotKeyManager
    private let scanner: AppScanner

    private let loginSwitch = NSSwitch()
    private let statusBarIconSwitch = NSSwitch()
    private let englishSwitch = NSSwitch()
    private let approvalMessage = NSStackView()
    private let hiddenMenuBarHint = NSTextField(wrappingLabelWithString: L10n.Settings.hiddenMenuBarIconHint())
    private let shortcutPicker = NSPopUpButton(frame: .zero, pullsDown: false)
    private let directoryTable = ScanDirectoryTableView()
    private let indexedCount = NSTextField(labelWithString: "")
    private let emptyDirectories = NSTextField(labelWithString: L10n.Settings.emptyFoldersHint())
    private let removeButton = NSButton()

    private var directories: [String] = []
    private var directoryExists: [String: Bool] = [:]
    private var directoryCheck: Task<Void, Never>?
    private var loginTask: Task<Void, Never>?
    private var isUpdatingLoginItem = false

    var onPreferredHeightChanged: (() -> Void)?
    var onHotKeyChanged: (() -> Void)?
    var onStatusBarIconChanged: (() -> Void)?

    init(preferences: AppPreferences, hotKeys: HotKeyManager, scanner: AppScanner) {
        self.preferences = preferences
        self.hotKeys = hotKeys
        self.scanner = scanner
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    isolated deinit {
        cancelTasks()
    }

    override func loadView() {
        let page = NSView()
        let sections = SettingsLayout.verticalStack(spacing: 14)
        sections.translatesAutoresizingMaskIntoConstraints = false
        page.addSubview(sections)
        NSLayoutConstraint.activate([
            sections.topAnchor.constraint(equalTo: page.topAnchor, constant: 14),
            sections.leadingAnchor.constraint(equalTo: page.leadingAnchor, constant: SettingsLayout.pageInset),
            sections.trailingAnchor.constraint(equalTo: page.trailingAnchor, constant: -SettingsLayout.pageInset),
            sections.widthAnchor.constraint(equalToConstant: SettingsLayout.cardWidth),
            sections.bottomAnchor.constraint(equalTo: page.bottomAnchor, constant: -12)
        ])

        indexedCount.font = .systemFont(ofSize: 11)
        indexedCount.textColor = .secondaryLabelColor

        let generalSection = makeSection(L10n.Settings.generalSection(), card: makeGeneralCard())
        let foldersSection = makeSection(L10n.Settings.searchFoldersSection(), card: makeDirectoriesCard(), detail: indexedCount)
        SettingsLayout.append(generalSection, to: sections)
        SettingsLayout.append(foldersSection, to: sections)
        sections.setCustomSpacing(10, after: foldersSection)
        SettingsLayout.append(makeFooter(), to: sections)
        view = page
    }

    func refreshAll() {
        refreshLoginItemAsync()
        statusBarIconSwitch.state = preferences.showStatusBarIcon ? .on : .off
        updateHiddenMenuBarHint(notifyHeightChange: false)
        englishSwitch.state = preferences.switchToEnglishOnOpen ? .on : .off
        selectActiveShortcut()
        updateIndexedAppCount()
        reloadDirectories(selecting: selectedDirectory, forceCheck: true)
    }

    func handleWindowDidBecomeKey() {
        refreshLoginItemAsync()
        checkDirectories()
    }

    func cancelTasks() {
        directoryCheck?.cancel()
        directoryCheck = nil
        loginTask?.cancel()
        loginTask = nil
    }

    func updateIndexedAppCount() {
        indexedCount.stringValue = L10n.Settings.indexedAppsCount(scanner.indexedAppCount)
    }

    private func makeGeneralCard() -> SettingsCardView {
        loginSwitch.target = self
        loginSwitch.action = #selector(changeLoginItem)
        statusBarIconSwitch.target = self
        statusBarIconSwitch.action = #selector(changeStatusBarIcon)
        englishSwitch.target = self
        englishSwitch.action = #selector(changeEnglish)

        let approvalLabel = NSTextField(wrappingLabelWithString: L10n.Settings.loginApprovalHint())
        approvalLabel.font = .systemFont(ofSize: 11)
        approvalLabel.textColor = .secondaryLabelColor
        approvalLabel.preferredMaxLayoutWidth = SettingsLayout.rowWidth - 190
        approvalLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        approvalMessage.orientation = .horizontal
        approvalMessage.alignment = .centerY
        approvalMessage.spacing = 6
        approvalMessage.addArrangedSubview(warningIcon())
        approvalMessage.addArrangedSubview(approvalLabel)
        approvalMessage.addArrangedSubview(makeSmallButton(L10n.Common.openSystemSettings(), action: #selector(openLoginItemSettings)))
        approvalMessage.widthAnchor.constraint(equalToConstant: SettingsLayout.rowWidth).isActive = true
        approvalMessage.isHidden = true

        hiddenMenuBarHint.font = .systemFont(ofSize: 11)
        hiddenMenuBarHint.textColor = .secondaryLabelColor
        hiddenMenuBarHint.preferredMaxLayoutWidth = SettingsLayout.rowWidth
        hiddenMenuBarHint.widthAnchor.constraint(equalToConstant: SettingsLayout.rowWidth).isActive = true
        hiddenMenuBarHint.isHidden = preferences.showStatusBarIcon

        let rows = SettingsLayout.verticalStack(spacing: 0)
        SettingsLayout.append(switchRow(L10n.Settings.launchAtLogin(), control: loginSwitch), to: rows)
        rows.addArrangedSubview(approvalMessage)
        rows.setCustomSpacing(5, after: approvalMessage)
        SettingsLayout.append(insetDivider(), to: rows)
        SettingsLayout.append(switchRow(L10n.Settings.showMenuBarIcon(), control: statusBarIconSwitch), to: rows)
        rows.addArrangedSubview(hiddenMenuBarHint)
        rows.setCustomSpacing(6, after: hiddenMenuBarHint)
        SettingsLayout.append(insetDivider(), to: rows)
        SettingsLayout.append(switchRow(L10n.Settings.switchToEnglishInput(), control: englishSwitch), to: rows)
        SettingsLayout.append(insetDivider(), to: rows)

        shortcutPicker.addItems(withTitles: HotKeyPreset.allCases.map(\.displayName))
        shortcutPicker.controlSize = .small
        shortcutPicker.target = self
        shortcutPicker.action = #selector(changeShortcut)
        SettingsLayout.append(formRow(L10n.Settings.shortcut(), control: shortcutPicker), to: rows)

        let card = SettingsCardView()
        SettingsLayout.pin(
            rows,
            to: card,
            horizontal: SettingsLayout.cardInset,
            vertical: SettingsLayout.cardInset,
            leading: SettingsLayout.titleInset
        )
        return card
    }

    private func makeDirectoriesCard() -> SettingsCardView {
        directoryTable.headerView = nil
        directoryTable.style = .plain
        directoryTable.rowHeight = 26
        directoryTable.intercellSpacing = .zero
        directoryTable.backgroundColor = .clear
        directoryTable.usesAlternatingRowBackgroundColors = false
        directoryTable.setAccessibilityLabel(L10n.Settings.searchFoldersSection())
        directoryTable.dataSource = self
        directoryTable.delegate = self
        directoryTable.target = self
        directoryTable.doubleAction = #selector(openSelectedDirectory)
        directoryTable.deleteAction = #selector(removeDirectory)

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("directory"))
        column.minWidth = 100
        column.width = SettingsLayout.cardWidth
        column.resizingMask = .autoresizingMask
        directoryTable.addTableColumn(column)
        directoryTable.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        directoryTable.autoresizingMask = [.width]

        let scroll = NSScrollView()
        scroll.borderType = .noBorder
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.documentView = directoryTable

        let list = NSView()
        SettingsLayout.pin(scroll, to: list)
        emptyDirectories.font = .systemFont(ofSize: 12)
        emptyDirectories.textColor = .secondaryLabelColor
        emptyDirectories.translatesAutoresizingMaskIntoConstraints = false
        list.addSubview(emptyDirectories)
        NSLayoutConstraint.activate([
            list.heightAnchor.constraint(equalToConstant: 130),
            emptyDirectories.centerXAnchor.constraint(equalTo: list.centerXAnchor),
            emptyDirectories.centerYAnchor.constraint(equalTo: list.centerYAnchor)
        ])

        let add = NSButton()
        configureToolbarButton(add, title: L10n.Settings.addFolder(), symbol: "plus", action: #selector(addDirectory), iconOnly: true)
        configureToolbarButton(removeButton, title: L10n.Settings.removeFolder(), symbol: "minus", action: #selector(removeDirectory), iconOnly: true)
        removeButton.isEnabled = false
        let restore = NSButton()
        configureToolbarButton(restore, title: L10n.Settings.resetDefaults(), action: #selector(restoreDirectories))
        restore.contentTintColor = .secondaryLabelColor
        let scan = NSButton()
        configureToolbarButton(scan, title: L10n.Settings.rescan(), symbol: "arrow.clockwise", action: #selector(rescan))

        let actions = SettingsLayout.horizontalStack([add, removeButton, SettingsLayout.flexibleSpacer(), restore, scan])
        let toolbar = NSView()
        SettingsLayout.pin(actions, to: toolbar, horizontal: 8)
        toolbar.heightAnchor.constraint(equalToConstant: 28).isActive = true

        let rows = SettingsLayout.verticalStack(spacing: 0)
        for subview in [list, SettingsLayout.makeSeparator(), toolbar] {
            SettingsLayout.append(subview, to: rows)
        }
        let card = SettingsCardView()
        SettingsLayout.pin(rows, to: card)
        return card
    }

    private func makeSection(_ title: String, card: SettingsCardView, detail: NSView? = nil) -> NSStackView {
        let heading = NSTextField(labelWithString: title)
        heading.font = .systemFont(ofSize: 13, weight: .semibold)
        let header = SettingsLayout.horizontalStack(
            [heading, SettingsLayout.flexibleSpacer()] + (detail.map { [$0] } ?? [])
        )
        let headerView = NSView()
        SettingsLayout.pin(header, to: headerView, horizontal: SettingsLayout.cardInset, leading: SettingsLayout.titleInset)
        let section = SettingsLayout.verticalStack(spacing: 6)
        SettingsLayout.append(headerView, to: section)
        SettingsLayout.append(card, to: section)
        return section
    }

    private func makeFooter() -> NSView {
        let shortVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
        let buildVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String

        let versionLabel = NSTextField(labelWithString: "Loupe v\(shortVersion)")
        versionLabel.font = .systemFont(ofSize: 11)
        versionLabel.textColor = .tertiaryLabelColor
        versionLabel.toolTip = L10n.Settings.versionTooltip(version: shortVersion, build: buildVersion)

        let authorButton = SettingsLinkButton(
            title: "YPJCoding",
            toolTip: L10n.Settings.authorProfileTooltip(),
            target: self,
            action: #selector(openAuthorProfile)
        )
        let dot = NSTextField(labelWithString: "·")
        dot.font = .systemFont(ofSize: 11)
        dot.textColor = .tertiaryLabelColor

        let repoButton = SettingsLinkButton(
            title: "GitHub",
            symbol: "arrow.up.right",
            toolTip: L10n.Settings.projectRepositoryTooltip(),
            target: self,
            action: #selector(openProjectRepository)
        )

        let row = SettingsLayout.horizontalStack([versionLabel, SettingsLayout.flexibleSpacer(), authorButton, dot, repoButton])
        row.spacing = 5
        let container = NSView()
        SettingsLayout.pin(row, to: container, horizontal: SettingsLayout.cardInset, leading: SettingsLayout.titleInset)
        return container
    }

    @objc private func openAuthorProfile() {
        NSWorkspace.shared.open(ProjectLinks.authorProfile)
    }

    @objc private func openProjectRepository() {
        NSWorkspace.shared.open(ProjectLinks.repository)
    }

    private func switchRow(_ title: String, control: NSSwitch) -> NSStackView {
        control.controlSize = .small
        return formRow(title, control: control)
    }

    private func formRow(_ title: String, control: NSControl) -> NSStackView {
        let label = NSTextField(labelWithString: title)
        control.setAccessibilityLabel(title)
        let row = SettingsLayout.horizontalStack([label, SettingsLayout.flexibleSpacer(), control])
        row.heightAnchor.constraint(greaterThanOrEqualToConstant: 36).isActive = true
        return row
    }

    private func insetDivider() -> NSView {
        let container = NSView()
        SettingsLayout.pin(SettingsLayout.makeSeparator(), to: container, horizontal: 3)
        return container
    }

    private func warningIcon() -> NSImageView {
        let image = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: L10n.Common.warning())?
            .withSymbolConfiguration(.init(pointSize: 11, weight: .medium))
        let icon = NSImageView()
        icon.image = image
        icon.contentTintColor = .systemOrange
        icon.widthAnchor.constraint(equalToConstant: 14).isActive = true
        return icon
    }

    private func makeSmallButton(_ title: String, action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.controlSize = .small
        return button
    }

    private func configureToolbarButton(
        _ button: NSButton,
        title: String,
        symbol: String? = nil,
        action: Selector,
        iconOnly: Bool = false
    ) {
        button.title = iconOnly ? "" : title
        button.target = self
        button.action = action
        button.controlSize = .small
        button.isBordered = false
        button.font = .systemFont(ofSize: 11, weight: .medium)
        button.toolTip = title
        button.setAccessibilityLabel(title)
        if let symbol {
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 11, weight: .medium))
            button.imagePosition = iconOnly ? .imageOnly : .imageLeading
        }
        button.widthAnchor.constraint(greaterThanOrEqualToConstant: iconOnly ? 24 : 54).isActive = true
        button.heightAnchor.constraint(equalToConstant: 24).isActive = true
    }

    private func applyLoginItemStatus(_ status: SMAppService.Status) {
        loginSwitch.state = (status == .enabled || status == .requiresApproval) ? .on : .off
        let shouldHide = status != .requiresApproval
        guard approvalMessage.isHidden != shouldHide else { return }
        approvalMessage.isHidden = shouldHide
        onPreferredHeightChanged?()
    }

    private func refreshLoginItemAsync() {
        guard !isUpdatingLoginItem else { return }
        loginTask?.cancel()
        loginTask = Task { [weak self] in
            let status = await LoginItemManager.fetchStatus()
            guard let self, !Task.isCancelled, !self.isUpdatingLoginItem else { return }
            self.applyLoginItemStatus(status)
        }
    }

    @objc private func changeLoginItem() {
        let desired = loginSwitch.state == .on
        isUpdatingLoginItem = true
        loginSwitch.isEnabled = false
        loginTask?.cancel()
        loginTask = Task { [weak self] in
            guard let self else { return }
            defer {
                self.isUpdatingLoginItem = false
                self.loginSwitch.isEnabled = true
            }
            do {
                let status = try await LoginItemManager.setEnabled(desired)
                guard !Task.isCancelled else { return }
                self.applyLoginItemStatus(status)
            } catch {
                let latestStatus = await LoginItemManager.fetchStatus()
                guard !Task.isCancelled else { return }
                if (latestStatus != .requiresApproval || !desired), let window = self.view.window {
                    let alert = NSAlert(error: error)
                    alert.messageText = L10n.Settings.loginErrorTitle()
                    alert.beginSheetModal(for: window, completionHandler: nil)
                }
                self.applyLoginItemStatus(latestStatus)
            }
        }
    }

    @objc private func openLoginItemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    @objc private func changeStatusBarIcon() {
        preferences.showStatusBarIcon = statusBarIconSwitch.state == .on
        updateHiddenMenuBarHint(notifyHeightChange: true)
        onStatusBarIconChanged?()
    }

    private func updateHiddenMenuBarHint(notifyHeightChange: Bool) {
        let shouldHide = preferences.showStatusBarIcon
        guard hiddenMenuBarHint.isHidden != shouldHide else { return }
        hiddenMenuBarHint.isHidden = shouldHide
        if notifyHeightChange {
            onPreferredHeightChanged?()
        }
    }

    @objc private func changeEnglish() {
        preferences.switchToEnglishOnOpen = englishSwitch.state == .on
    }

    private func selectActiveShortcut() {
        if let preset = hotKeys.activePreset {
            shortcutPicker.selectItem(withTitle: preset.displayName)
        } else {
            shortcutPicker.select(nil)
        }
    }

    @objc private func changeShortcut() {
        let index = shortcutPicker.indexOfSelectedItem
        guard HotKeyPreset.allCases.indices.contains(index) else { return }
        let preset = HotKeyPreset.allCases[index]
        do {
            try hotKeys.apply(preset)
            preferences.hotKeyPreset = preset
            onHotKeyChanged?()
        } catch {
            selectActiveShortcut()
            onHotKeyChanged?()
            showShortcutError(error, for: preset)
        }
    }

    private func showShortcutError(_ error: Error, for preset: HotKeyPreset) {
        guard let window = view.window else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L10n.HotKey.cannotSetTitle(preset: preset.displayName)
        let status = hotKeys.activePreset.map { L10n.HotKey.stillUsing(preset: $0.displayName) } ?? L10n.HotKey.noActiveShortcut()
        alert.informativeText = [error.localizedDescription, preset.conflictHint, status].joined(separator: "\n")
        alert.addButton(withTitle: L10n.Common.ok())
        alert.addButton(withTitle: L10n.Common.openSystemSettings())
        alert.beginSheetModal(for: window) { [weak self] response in
            if response == .alertSecondButtonReturn { self?.openKeyboardSettings() }
        }
    }

    private func openKeyboardSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    private var selectedDirectory: String? {
        let row = directoryTable.selectedRow
        return directories.indices.contains(row) ? directories[row] : nil
    }

    private func reloadDirectories(selecting path: String?, forceCheck: Bool = true) {
        directories = preferences.scanDirectories
        directoryExists = directoryExists.filter { directories.contains($0.key) }
        directoryTable.reloadData()
        emptyDirectories.isHidden = !directories.isEmpty
        if let path, let normalized = ScanDirectory.normalizeValidated(path),
           let row = directories.firstIndex(where: { ScanDirectory.normalizeValidated($0) == normalized }) {
            directoryTable.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            directoryTable.scrollRowToVisible(row)
        } else {
            directoryTable.deselectAll(nil)
        }
        removeButton.isEnabled = selectedDirectory != nil
        if forceCheck { checkDirectories() }
    }

    private func checkDirectories() {
        directoryCheck?.cancel()
        let paths = directories
        directoryCheck = Task.detached(priority: .utility) { [weak self] in
            var result: [String: Bool] = [:]
            for path in paths {
                guard !Task.isCancelled else { return }
                guard let normalized = ScanDirectory.normalizeValidated(path) else {
                    result[path] = false
                    continue
                }
                var isDirectory: ObjCBool = false
                let exists = FileManager.default.fileExists(atPath: normalized, isDirectory: &isDirectory)
                result[path] = exists && isDirectory.boolValue
            }
            guard !Task.isCancelled else { return }
            let finalResult = result
            await MainActor.run { [weak self] in
                guard let self, self.directories == paths else { return }
                self.directoryCheck = nil
                guard finalResult != self.directoryExists else { return }
                self.directoryExists = finalResult
                let rows = IndexSet(integersIn: self.directories.indices)
                self.directoryTable.reloadData(forRowIndexes: rows, columnIndexes: IndexSet(integer: 0))
            }
        }
    }

    private func saveDirectories(_ paths: [String], selecting path: String? = nil) {
        preferences.scanDirectories = paths
        reloadDirectories(selecting: path, forceCheck: true)
        scanner.refresh(force: true)
    }

    @objc private func addDirectory() {
        guard let window = view.window else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = L10n.Settings.addButtonPrompt()
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let self, let path = panel.url?.path else { return }
            let updated = ScanDirectory.adding(path, to: self.directories)
            if updated == self.directories {
                self.reloadDirectories(selecting: path, forceCheck: true)
            } else {
                self.saveDirectories(updated, selecting: path)
            }
        }
    }

    @objc private func removeDirectory() {
        guard let path = selectedDirectory else { return }
        let row = directoryTable.selectedRow
        let remaining = ScanDirectory.removing(path, from: directories)
        let adjacent = remaining.isEmpty ? nil : remaining[min(row, remaining.count - 1)]
        saveDirectories(remaining, selecting: adjacent)
    }

    @objc private func openSelectedDirectory() {
        guard directories.indices.contains(directoryTable.clickedRow) else { return }
        let path = directories[directoryTable.clickedRow]
        guard let normalized = ScanDirectory.normalizeValidated(path),
              NSWorkspace.shared.open(URL(filePath: normalized, directoryHint: .isDirectory)) else {
            NSSound.beep()
            checkDirectories()
            return
        }
    }

    @objc private func restoreDirectories() {
        saveDirectories(ScanDirectory.restoringDefaults())
    }

    @objc private func rescan() {
        scanner.refresh(force: true)
        checkDirectories()
    }

    func numberOfRows(in tableView: NSTableView) -> Int { directories.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let cell = tableView.makeView(withIdentifier: ScanDirectoryCell.reuseIdentifier, owner: self) as? ScanDirectoryCell
            ?? ScanDirectoryCell()
        cell.identifier = ScanDirectoryCell.reuseIdentifier
        let path = directories[row]
        cell.configure(path: path, missing: directoryExists[path] == false)
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        removeButton.isEnabled = selectedDirectory != nil
    }
}
