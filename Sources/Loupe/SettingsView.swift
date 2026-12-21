import AppKit
import LoupeCore
import SwiftUI

// MARK: - General tab

/// Tab 1: login item, menu bar icon, input source, launcher shortcut and the scanned folders.
///
/// The four switches keep the native grouped `Form` card, while the scanned-folders list is a
/// borderless native `NSTableView` (see `ScanDirectoryListView`) in a hand-built card at the
/// same 20pt side margins — no grouped-`Form` whitespace bleeding around the list. Everything
/// sits in one indicator-less scroll view so the fixed 480×440 host never clips a row, even
/// when the login-approval or hidden-menu-bar hints expand.
@MainActor
struct GeneralSettingsView: View {
    let model: SettingsModel

    var body: some View {
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                Form {
                    Section {
                        loginItemRows
                        menuBarIconRows
                        englishInputRow
                        shortcutRow
                    }
                }
                .formStyle(.grouped)
                .scrollDisabled(true)

                directoriesSection
                    .padding(.horizontal, 20)
                    .padding(.bottom, 20)
            }
        }
        .scrollIndicators(.hidden)
    }

    // MARK: Login at login

    @ViewBuilder
    private var loginItemRows: some View {
        Toggle(
            L10n.Settings.launchAtLogin(),
            isOn: Binding(
                get: { model.isLaunchAtLoginOn },
                set: { model.setLaunchAtLogin($0) }
            )
        )
        .toggleStyle(.switch)
        .disabled(model.isUpdatingLoginItem)

        if model.needsLoginApproval {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .imageScale(.small)
                    .foregroundStyle(.orange)
                    .accessibilityHidden(true)
                Text(L10n.Settings.loginApprovalHint())
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Button(L10n.Common.openSystemSettings()) {
                    model.openLoginItemSettings()
                }
                .controlSize(.small)
                .fixedSize()
            }
        }
    }

    // MARK: Menu bar icon

    @ViewBuilder
    private var menuBarIconRows: some View {
        Toggle(
            L10n.Settings.showMenuBarIcon(),
            isOn: Binding(
                get: { model.showMenuBarIcon },
                set: { model.setShowMenuBarIcon($0) }
            )
        )
        .toggleStyle(.switch)

        if !model.showMenuBarIcon {
            Text(L10n.Settings.hiddenMenuBarIconHint())
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Input source

    private var englishInputRow: some View {
        Toggle(
            L10n.Settings.switchToEnglishInput(),
            isOn: Binding(
                get: { model.switchToEnglishInput },
                set: { model.setSwitchToEnglishInput($0) }
            )
        )
        .toggleStyle(.switch)
    }

    // MARK: Launcher shortcut

    @ViewBuilder
    private var shortcutRow: some View {
        // `.center` alignment (not `LabeledContent`'s first-text-baseline) so the label
        // and the AppKit recorder — which has no matching text baseline — sit on the
        // same horizontal line instead of the recorder sinking below the label.
        HStack(alignment: .center) {
            Text(L10n.Settings.shortcut())
            Spacer(minLength: 8)
            ShortcutRecorderView(model: model, kind: .launcher)
                .frame(
                    width: ShortcutRecorderControl.preferredSize.width,
                    height: ShortcutRecorderControl.preferredSize.height
                )
        }

        if let message = model.launcherShortcutMessage, !message.isEmpty {
            Text(message)
                .font(.caption)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Search folders

    private var directoriesSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(L10n.Settings.searchFoldersSection())
                    .font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 4)
                Text(L10n.Settings.indexedAppsCount(model.indexedAppCount))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            VStack(spacing: 0) {
                ScanDirectoryListView(
                    directories: model.scanDirectories,
                    missingDirectories: model.missingDirectories,
                    selectedDirectory: model.selectedDirectory,
                    onSelect: { model.selectDirectory($0) },
                    onOpen: { model.openDirectoryInFinder($0) },
                    onDeleteSelected: { model.removeSelectedDirectory() }
                )
                .frame(height: 114)

                Rectangle()
                    .fill(Color(nsColor: .separatorColor))
                    .frame(height: 0.5)

                directoryActionsRow
            }
            .background(Color(nsColor: .quaternaryLabelColor).opacity(0.28))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color(nsColor: .separatorColor).opacity(0.5), lineWidth: 0.5)
            )
        }
    }

    private var directoryActionsRow: some View {
        HStack(spacing: 2) {
            Button {
                model.addDirectory()
            } label: {
                Image(systemName: "plus")
                    .frame(width: 22, height: 20)
            }
            .help(L10n.Settings.addFolder())
            .accessibilityLabel(L10n.Settings.addFolder())

            Button {
                model.removeSelectedDirectory()
            } label: {
                Image(systemName: "minus")
                    .frame(width: 22, height: 20)
            }
            .disabled(model.selectedDirectory == nil)
            .help(L10n.Settings.removeFolder())
            .accessibilityLabel(L10n.Settings.removeFolder())

            Spacer(minLength: 8)

            // A wider 12pt gap keeps the rescan icon from visually sticking to "Reset".
            // Explicit label (never `Button(title, systemImage:)`) so the rescan
            // button hugs its icon + title instead of a wide blank title slot.
            HStack(spacing: 12) {
                Button(L10n.Settings.resetDefaults()) {
                    model.restoreDefaultDirectories()
                }
                .help(L10n.Settings.resetDefaults())

                Button {
                    model.rescan()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.clockwise")
                            .imageScale(.small)
                        Text(L10n.Settings.rescan())
                    }
                }
                .help(L10n.Settings.rescan())
            }
        }
        .buttonStyle(.borderless)
        .controlSize(.small)
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 8)
        .frame(height: 28)
    }

}

// MARK: - Clipboard tab

/// Tab 2: the clipboard master switch, the shortcut recorder, the Accessibility status and the
/// destructive history actions.
@MainActor
struct ClipboardSettingsView: View {
    let model: SettingsModel

    var body: some View {
        Form {
            Section {
                Toggle(
                    L10n.Settings.enableClipboard(),
                    isOn: Binding(
                        get: { model.clipboardEnabled },
                        set: { model.setClipboardEnabled($0) }
                    )
                )
                .toggleStyle(.switch)

                // `.center` alignment (not `LabeledContent`'s first-text-baseline) so the label
                // and the AppKit recorder — which has no matching text baseline — sit on the
                // same horizontal line instead of the recorder sinking below the label.
                HStack(alignment: .center) {
                    Text(L10n.Settings.clipboardShortcut())
                        .foregroundStyle(model.clipboardEnabled ? .primary : .secondary)
                    Spacer(minLength: 8)
                    ShortcutRecorderView(model: model, kind: .clipboard)
                        .frame(
                            width: ShortcutRecorderControl.preferredSize.width,
                            height: ShortcutRecorderControl.preferredSize.height
                        )
                }
                .disabled(!model.clipboardEnabled)

                if let message = model.clipboardShortcutMessage, !message.isEmpty {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Section {
                accessibilityRow
                historyRow
            } header: {
                Text(L10n.Settings.permissionsAndHistorySection())
            } footer: {
                Text(L10n.Settings.accessibilityHint())
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Accessibility

    private var accessibilityRow: some View {
        LabeledContent(L10n.Settings.accessibilityPermission()) {
            HStack(spacing: 8) {
                StatusCapsule(
                    text: model.isAccessibilityTrusted
                        ? L10n.Settings.accessibilityGranted()
                        : L10n.Settings.accessibilityDenied(),
                    tint: model.isAccessibilityTrusted ? .green : .orange
                )
                if !model.isAccessibilityTrusted {
                    Button(L10n.Settings.accessibilityGrantAction()) {
                        model.openAccessibilitySettings()
                    }
                    .controlSize(.small)
                }
            }
        }
    }

    // MARK: History

    /// Label on the leading side, destructive action on the trailing side — the same
    /// left/right alignment as every other row instead of a lonely left-aligned button.
    private var historyRow: some View {
        LabeledContent(L10n.Settings.historyLabel()) {
            Button(L10n.Settings.clearHistory(), role: .destructive) {
                model.requestClearHistory()
            }
            .controlSize(.small)
            .disabled(!model.clipboardEnabled)
        }
    }
}

// MARK: - About tab

/// Tab 3: app identity, version and the project links (moved out of the old General footer).
@MainActor
struct AboutSettingsView: View {
    var body: some View {
        let shortVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
        let buildVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String

        VStack(spacing: 0) {
            VStack(spacing: 6) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 64, height: 64)
                    .accessibilityHidden(true)
                Text("Loupe")
                    .font(.title2.weight(.semibold))
                Text("v\(shortVersion)")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .help(L10n.Settings.versionTooltip(version: shortVersion, build: buildVersion))
                    .accessibilityLabel(L10n.Settings.versionTooltip(version: shortVersion, build: buildVersion))
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 28)
            .padding(.bottom, 12)

            Form {
                Section {
                    LabeledContent(L10n.Settings.authorLabel()) {
                        ExternalLink(
                            title: "YPJCoding",
                            symbol: "arrow.up.right",
                            destination: SettingsModel.authorProfileURL,
                            toolTip: L10n.Settings.authorProfileTooltip()
                        )
                    }
                    LabeledContent(L10n.Settings.repositoryLabel()) {
                        ExternalLink(
                            title: "GitHub",
                            symbol: "arrow.up.right",
                            destination: SettingsModel.repositoryURL,
                            toolTip: L10n.Settings.projectRepositoryTooltip()
                        )
                    }
                }
            }
            .formStyle(.grouped)
        }
    }
}

/// External link used by the About tab: secondary, compact,
/// pointer-cursor, with the tooltip doubling as the accessibility label.
@MainActor
private struct ExternalLink: View {
    let title: String
    let symbol: String?
    let destination: URL
    let toolTip: String

    var body: some View {
        Link(destination: destination) {
            HStack(spacing: 2) {
                Text(title)
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 9, weight: .medium))
                }
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(toolTip)
        .accessibilityLabel(toolTip)
    }
}

// MARK: - Shared bits

/// Small tinted capsule used for inline status ("Missing", "Granted", "Not granted").
@MainActor
struct StatusCapsule: View {
    let text: String
    let tint: Color

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule(style: .continuous).fill(tint.opacity(0.16)))
            .fixedSize()
    }
}

// MARK: - Shortcut recorder bridge

/// Bridges the AppKit `ShortcutRecorderControl` into the SwiftUI Form.
///
/// SwiftUI re-evaluates `updateNSView` on every observable change of the settings model, so the
/// bridge is careful to only push state into the control while it is idle: an in-flight
/// recording (`isRecording`) is never cancelled or re-labelled by a re-render.
@MainActor
struct ShortcutRecorderView: NSViewRepresentable {
    let model: SettingsModel
    let kind: SettingsModel.ShortcutKind

    func makeNSView(context: Context) -> ShortcutRecorderControl {
        let control = ShortcutRecorderControl()
        switch kind {
        case .launcher:
            control.setAccessibilityLabel(L10n.Settings.shortcut())
            control.toolTip = nil
            control.binding = model.launcherHotKey
            control.onCommit = { [model] binding in model.commitLauncherShortcut(binding) }
            control.onClear = { [model] in model.clearLauncherShortcut() }
            control.onMessage = { [model] message in model.showLauncherShortcutMessage(message) }
            control.onCancel = { [model] in model.cancelLauncherShortcutRecording() }
        case .clipboard:
            control.setAccessibilityLabel(L10n.Settings.clipboardShortcut())
            control.toolTip = L10n.Settings.clipboardShortcutHint()
            control.binding = model.clipboardHotKey
            control.isEnabled = model.clipboardEnabled
            control.onCommit = { [model] binding in model.commitClipboardShortcut(binding) }
            control.onClear = { [model] in model.clearClipboardShortcut() }
            control.onMessage = { [model] message in model.showClipboardShortcutMessage(message) }
            control.onCancel = { [model] in model.cancelClipboardShortcutRecording() }
        }
        control.onRecordingChanged = { [model, kind] recording in model.setShortcutRecording(recording, for: kind) }
        return control
    }

    func updateNSView(_ control: ShortcutRecorderControl, context: Context) {
        guard !control.isRecording else { return }
        switch kind {
        case .launcher:
            if control.binding != model.launcherHotKey {
                control.binding = model.launcherHotKey
            }
        case .clipboard:
            if control.binding != model.clipboardHotKey {
                control.binding = model.clipboardHotKey
            }
            if control.isEnabled != model.clipboardEnabled {
                control.isEnabled = model.clipboardEnabled
            }
        }
    }

    /// The control pins itself to a fixed width/height with Auto Layout constraints, so the
    /// hosting view has to be told that size explicitly.
    func sizeThatFits(
        _ proposal: ProposedViewSize,
        nsView: ShortcutRecorderControl,
        context: Context
    ) -> CGSize? {
        ShortcutRecorderControl.preferredSize
    }
}
