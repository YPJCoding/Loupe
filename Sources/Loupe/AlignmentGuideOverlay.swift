import AppKit
import LoupeCore

@MainActor
final class AlignmentGuideOverlay: NSWindow {
    private let guides: AlignmentGuideView

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(screen: NSScreen, barWidth: CGFloat, windowLevel: NSWindow.Level) {
        let origin = screen.frame.origin
        let top = LauncherPosition.defaultPosition.topCenter(in: screen.visibleFrame)
        let scale = max(1, screen.backingScaleFactor)
        guides = AlignmentGuideView(
            frame: NSRect(origin: .zero, size: screen.frame.size),
            topCenter: NSPoint(x: top.x - origin.x, y: top.y - origin.y),
            barWidth: barWidth,
            pixelWidth: 1 / scale
        )
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        level = windowLevel
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        contentView = guides
        setFrame(screen.frame, display: false)
    }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    func update(horizontalSnap: Bool, verticalSnap: Bool) {
        guides.update(horizontalSnap: horizontalSnap, verticalSnap: verticalSnap)
    }
}

@MainActor
private final class AlignmentGuideView: NSView {
    private let topCenter: NSPoint
    private let barWidth: CGFloat
    private let pixelWidth: CGFloat
    private let horizontalLine = CALayer()
    private let leftLine = CALayer()
    private let rightLine = CALayer()
    private var horizontalSnap = false
    private var verticalSnap = false

    init(frame: NSRect, topCenter: NSPoint, barWidth: CGFloat, pixelWidth: CGFloat) {
        self.topCenter = topCenter
        self.barWidth = barWidth
        self.pixelWidth = pixelWidth
        super.init(frame: frame)
        wantsLayer = true
        for line in [horizontalLine, leftLine, rightLine] {
            line.actions = ["backgroundColor": NSNull(), "bounds": NSNull(), "position": NSNull()]
            layer?.addSublayer(line)
        }
        updateFrames()
        updateColors()
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        updateFrames()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    func update(horizontalSnap: Bool, verticalSnap: Bool) {
        guard self.horizontalSnap != horizontalSnap || self.verticalSnap != verticalSnap else { return }
        self.horizontalSnap = horizontalSnap
        self.verticalSnap = verticalSnap
        updateColors()
    }

    private func updateFrames() {
        func pixelOrigin(_ value: CGFloat) -> CGFloat { floor(value / pixelWidth) * pixelWidth }

        horizontalLine.frame = CGRect(
            x: bounds.minX,
            y: pixelOrigin(topCenter.y),
            width: bounds.width,
            height: pixelWidth
        )
        leftLine.frame = CGRect(
            x: pixelOrigin(topCenter.x - barWidth / 2),
            y: bounds.minY,
            width: pixelWidth,
            height: bounds.height
        )
        rightLine.frame = CGRect(
            x: pixelOrigin(topCenter.x + barWidth / 2),
            y: bounds.minY,
            width: pixelWidth,
            height: bounds.height
        )
    }

    private func updateColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            horizontalLine.backgroundColor = guideColor(highlighted: verticalSnap).cgColor
            let verticalColor = guideColor(highlighted: horizontalSnap).cgColor
            leftLine.backgroundColor = verticalColor
            rightLine.backgroundColor = verticalColor
        }
    }

    private func guideColor(highlighted: Bool) -> NSColor {
        NSColor.systemBlue.withAlphaComponent(highlighted ? 0.86 : 0.42)
    }
}
