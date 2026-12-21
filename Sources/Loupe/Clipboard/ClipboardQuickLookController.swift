import AppKit
import LoupeCore

/// Drives the image preview shown for the clipboard panel (`Space` on an image row).
///
/// The preview is Loupe's own Liquid Glass `ImagePreviewPanel`: a borderless,
/// `.nonactivatingPanel` that floats centered on the screen at `hostPanel.level + 1` and can
/// never become key or main. The clipboard panel therefore keeps keyboard focus the whole time —
/// `Space` toggles the preview, the arrow keys keep moving the list selection (the preview
/// follows image rows and closes on text rows) and `Esc` only ever dismisses the preview.
@MainActor
public final class ClipboardQuickLookController {
    private let paths: ClipboardPaths

    private var itemID: Int64?
    private var panel: ImagePreviewPanel?

    /// `true` while the preview panel is on screen.
    public private(set) var isShowing = false

    /// The record currently being previewed (nil when closed).
    public var previewingItemID: Int64? { itemID }

    /// Called **before** the preview goes on screen so the launcher can flag the preview state.
    public var onWillShow: (() -> Void)?
    /// Called after the preview closed. `restoreFocus == true` asks the host to put keyboard
    /// focus back on the launcher's search field (false when the launcher is hiding anyway).
    public var onDidClose: ((Bool) -> Void)?

    public init(paths: ClipboardPaths) {
        self.paths = paths
    }

    // MARK: - Present / close

    /// Shows the preview for `item` (image records only). Returns `false` when there is nothing
    /// previewable (missing file / not an image). `visibleFrame` is the frame of the screen the
    /// launcher lives on — the preview centers on it.
    @discardableResult
    public func present(item: ClipboardItem, in panel: NSPanel, visibleFrame: NSRect) -> Bool {
        guard let url = imageURL(for: item) else { return false }
        itemID = item.id
        if !isShowing {
            isShowing = true
            onWillShow?()
        }
        show(url: url, beside: panel, visibleFrame: visibleFrame)
        return true
    }

    /// Closes the preview. Idempotent.
    public func close(restoreFocus: Bool = true) {
        guard isShowing else { return }
        finish(restoreFocus: restoreFocus)
    }

    /// Keeps the preview in sync with the selected row while it is open: image rows switch the
    /// previewed image, every other row closes the preview.
    public func selectionDidChange(to item: ClipboardItem?, in panel: NSPanel, visibleFrame: NSRect) {
        guard isShowing else { return }
        guard let item, let url = imageURL(for: item) else {
            finish(restoreFocus: false)
            return
        }
        itemID = item.id
        show(url: url, beside: panel, visibleFrame: visibleFrame)
    }

    // MARK: - Internals

    private func imageURL(for item: ClipboardItem) -> URL? {
        guard item.kind == .image, let relative = item.imageRelativePath else { return nil }
        let url = paths.resolve(relative)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    private func show(url: URL, beside host: NSPanel, visibleFrame: NSRect) {
        let preview = panel ?? ImagePreviewPanel()
        panel = preview
        // A failed decode must end the preview; otherwise `isShowingQuickLook` would stay `true`
        // forever and `Esc` would never dismiss the clipboard panel again.
        preview.onLoadFailed = { [weak self] in
            self?.finish(restoreFocus: false)
        }
        preview.show(imageURL: url, beside: host, visibleFrame: visibleFrame)
    }

    private func finish(restoreFocus: Bool) {
        guard isShowing else { return }
        isShowing = false
        itemID = nil
        panel?.onLoadFailed = nil
        panel?.orderOut(nil)
        panel = nil
        onDidClose?(restoreFocus)
    }
}

// MARK: - Preview panel

/// Centered Liquid Glass preview for clipboard images.
///
/// A borderless, non-activating panel (`max 460 × 460pt`) floating centered over the launcher's
/// screen one level above it. It never becomes key / main and ignores the mouse, so the
/// clipboard panel keeps keyboard focus: `Space` toggles it closed and the arrow keys keep
/// driving the list selection.
@MainActor
final class ImagePreviewPanel: NSPanel {
    private static let maxSide: CGFloat = 460
    private static let minSide: CGFloat = 160
    private static let screenMargin: CGFloat = 8

    private let glass = NSGlassEffectView()
    private let contentContainer = NSView()
    private let imageView = NSImageView()
    private let borderLayer = CALayer()

    private var loadTask: Task<Void, Never>?
    private var currentURL: URL?
    /// Pixel size of the decoded image currently in `imageView`, kept so a same-image re-show can
    /// re-center without decoding again.
    private var currentPixelSize: CGSize?

    /// Called when the image could not be decoded so the host closes the preview state instead
    /// of leaving its "preview showing" flag stuck.
    var onLoadFailed: (() -> Void)?

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: Self.minSide, height: Self.minSide),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isReleasedWhenClosed = false
        isFloatingPanel = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]

        contentContainer.wantsLayer = true
        contentContainer.layer?.masksToBounds = false
        contentContainer.frame = NSRect(x: 0, y: 0, width: Self.minSide, height: Self.minSide)
        contentContainer.autoresizingMask = [.width, .height]

        glass.style = .regular
        glass.cornerRadius = 20
        glass.translatesAutoresizingMaskIntoConstraints = false
        contentContainer.addSubview(glass)

        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.imageAlignment = .alignCenter
        imageView.translatesAutoresizingMaskIntoConstraints = false
        // The panel frame is set explicitly (centered by `applyLayout`): the image's intrinsic
        // size must never push the window wider/taller or off-center once it is laid out.
        imageView.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        imageView.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        imageView.setContentHuggingPriority(.defaultLow, for: .horizontal)
        imageView.setContentHuggingPriority(.defaultLow, for: .vertical)
        let clip = NSView()
        clip.wantsLayer = true
        clip.layer?.masksToBounds = true
        clip.layer?.cornerRadius = 16
        clip.layer?.cornerCurve = .continuous
        clip.translatesAutoresizingMaskIntoConstraints = false
        clip.addSubview(imageView)
        glass.contentView = clip

        NSLayoutConstraint.activate([
            glass.topAnchor.constraint(equalTo: contentContainer.topAnchor),
            glass.bottomAnchor.constraint(equalTo: contentContainer.bottomAnchor),
            glass.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
            glass.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor),
            imageView.topAnchor.constraint(equalTo: clip.topAnchor, constant: 6),
            imageView.bottomAnchor.constraint(equalTo: clip.bottomAnchor, constant: -6),
            imageView.leadingAnchor.constraint(equalTo: clip.leadingAnchor, constant: 6),
            imageView.trailingAnchor.constraint(equalTo: clip.trailingAnchor, constant: -6)
        ])

        borderLayer.cornerRadius = 20
        borderLayer.cornerCurve = .continuous
        borderLayer.backgroundColor = nil
        borderLayer.zPosition = 10
        borderLayer.actions = ["bounds": NSNull(), "position": NSNull(), "borderColor": NSNull(), "borderWidth": NSNull()]
        contentContainer.layer?.addSublayer(borderLayer)

        contentView = contentContainer
        updateBorder()
    }

    required init?(coder: NSCoder) { nil }

    isolated deinit {
        loadTask?.cancel()
    }

    override func layoutIfNeeded() {
        super.layoutIfNeeded()
        updateBorderFrame()
    }

    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        super.setFrame(frameRect, display: flag)
        updateBorderFrame()
    }

    /// Loads (off the main thread) and shows `url` centered in `visibleFrame` — the screen the
    /// launcher lives on.
    func show(imageURL url: URL, beside host: NSPanel, visibleFrame: NSRect) {
        // Re-showing the image already on screen (or pressing Space again) must not trigger
        // another decode — but it still has to be re-centered, because the launcher may have
        // moved to another screen in the meantime.
        if currentURL == url, imageView.image != nil, let pixelSize = currentPixelSize {
            present(pixelSize: pixelSize, on: host, visibleFrame: visibleFrame)
            return
        }
        currentURL = url
        currentPixelSize = nil
        loadTask?.cancel()
        let maxPixel = Int(Self.maxSide * 2)
        loadTask = Task { @MainActor [weak self] in
            let decoded = await Task.detached(priority: .userInitiated) {
                Self.decode(url: url, maxPixel: maxPixel)
            }.value
            guard let self, !Task.isCancelled, self.currentURL == url else { return }
            guard let decoded else {
                // Decode failure must not leave the controller stuck in "preview showing".
                self.onLoadFailed?()
                return
            }
            let pixelSize = CGSize(width: decoded.width, height: decoded.height)
            self.imageView.image = NSImage(cgImage: decoded, size: pixelSize)
            self.currentPixelSize = pixelSize
            self.present(pixelSize: pixelSize, on: host, visibleFrame: visibleFrame)
        }
    }

    /// Lays the decoded image out at `pixelSize` and brings the panel to the front.
    private func present(pixelSize: CGSize, on host: NSPanel, visibleFrame: NSRect) {
        applyLayout(pixelSize: pixelSize, in: visibleFrame)
        updateBorder()
        level = NSWindow.Level(rawValue: host.level.rawValue + 1)
        orderFrontRegardless()
    }

    /// Centers the preview (at most `maxSide × maxSide`) in `visibleFrame`. It floats over the
    /// launcher instead of docking beside it, keeping a screen-edge margin so it can never spill
    /// off the display.
    private func applyLayout(pixelSize: CGSize, in visible: NSRect) {
        let margin = Self.screenMargin
        let maxWidth = max(Self.minSide, min(Self.maxSide, visible.width - 2 * margin))
        let maxHeight = max(Self.minSide, min(Self.maxSide, visible.height - 2 * margin))

        let aspect = pixelSize.height > 0 ? pixelSize.width / pixelSize.height : 1
        var width = maxWidth
        var height = width / max(0.01, aspect)
        if height > maxHeight {
            height = maxHeight
            width = height * aspect
        }
        width = max(Self.minSide, min(width, maxWidth))
        height = max(Self.minSide, min(height, maxHeight))

        // Center on the screen, clamped so the panel always stays inside the visible frame.
        let x = max(visible.minX + margin, min(visible.midX - width / 2, visible.maxX - margin - width))
        let y = max(visible.minY + margin, min(visible.midY - height / 2, visible.maxY - margin - height))

        let target = NSRect(x: x.rounded(), y: y.rounded(), width: width.rounded(), height: height.rounded())
        if frame != target || !isVisible {
            setFrame(target, display: true)
        }
        updateBorderFrame()
    }

    private func updateBorderFrame() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        borderLayer.frame = contentContainer.bounds
        CATransaction.commit()
    }

    private func updateBorder() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let scale = max(1, screen?.backingScaleFactor ?? backingScaleFactor)
            borderLayer.borderWidth = 1 / scale
            borderLayer.borderColor = (dark ? NSColor.white : NSColor.black)
                .withAlphaComponent(dark ? 0.18 : 0.10)
                .cgColor
        }
    }

    /// Down-samples the image with ImageIO off the main thread (never a full bitmap decode on a
    /// 20 MB PNG).
    private nonisolated static func decode(url: URL, maxPixel: Int) -> CGImage? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe), !data.isEmpty,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) > 0 else {
            return nil
        }
        let options: [String: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways as String: true,
            kCGImageSourceCreateThumbnailWithTransform as String: true,
            kCGImageSourceThumbnailMaxPixelSize as String: max(1, maxPixel)
        ]
        if let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
            return thumbnail
        }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}
