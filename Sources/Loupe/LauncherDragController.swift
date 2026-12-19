import AppKit
import LoupeCore

@MainActor
enum ScreenGeometry {
    /// Finds the screen containing `point` using closed edge bounds, falling back to the nearest screen.
    static func screen(containing point: NSPoint) -> NSScreen? {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return NSScreen.main }
        if let exact = screens.first(where: { screen in
            let r = screen.frame
            return point.x >= r.minX && point.x <= r.maxX && point.y >= r.minY && point.y <= r.maxY
        }) {
            return exact
        }
        return screens.min { lhs, rhs in
            squaredDistance(from: point, to: lhs.frame) < squaredDistance(from: point, to: rhs.frame)
        }
    }

    private static func squaredDistance(from point: NSPoint, to rect: NSRect) -> CGFloat {
        let dx = point.x < rect.minX ? rect.minX - point.x : (point.x > rect.maxX ? point.x - rect.maxX : 0)
        let dy = point.y < rect.minY ? rect.minY - point.y : (point.y > rect.maxY ? point.y - rect.maxY : 0)
        return dx * dx + dy * dy
    }
}

@MainActor
final class LauncherDragController: NSObject, NSGestureRecognizerDelegate {
    private struct State {
        let offset: NSPoint
        var screen: NSScreen
        var snappedHorizontally = false
        var snappedVertically = false
    }

    private weak var panel: LauncherPanel?
    private var drag: State?
    private var alignmentGuides: AlignmentGuideOverlay?
    private var mouseDownScreenLocation = NSPoint.zero

    var isDragging: Bool { drag != nil }

    init(panel: LauncherPanel) {
        self.panel = panel
        super.init()
    }

    func attach(to view: NSView) {
        let pan = NSPanGestureRecognizer(target: self, action: #selector(handleDrag(_:)))
        pan.delegate = self
        pan.delaysPrimaryMouseButtonEvents = false
        view.addGestureRecognizer(pan)
    }

    func gestureRecognizer(_ gestureRecognizer: NSGestureRecognizer, shouldAttemptToRecognizeWith event: NSEvent) -> Bool {
        guard let panel, panel.isVisible, event.type == .leftMouseDown,
              panel.canBeginDrag(atWindowLocation: event.locationInWindow) else {
            return false
        }
        mouseDownScreenLocation = NSEvent.mouseLocation
        return true
    }

    func cancel(save: Bool, restoreFocus: Bool = true) {
        finish(save: save, restoreFocus: restoreFocus)
    }

    @objc private func handleDrag(_ recognizer: NSPanGestureRecognizer) {
        let mouse = NSEvent.mouseLocation
        switch recognizer.state {
        case .began:
            guard let panel, let screen = ScreenGeometry.screen(containing: mouse) ?? NSScreen.main else { return }
            let top = panel.currentTopCenter
            let offset = NSPoint(x: top.x - mouseDownScreenLocation.x, y: top.y - mouseDownScreenLocation.y)
            drag = State(offset: offset, screen: screen)
            showAlignmentGuides(on: screen, panel: panel)
            move(to: mouse)
        case .changed:
            move(to: mouse)
        case .ended:
            move(to: mouse)
            finish(save: true, restoreFocus: true)
        case .cancelled, .failed:
            finish(save: false, restoreFocus: true)
        default:
            break
        }
    }

    private func showAlignmentGuides(on screen: NSScreen, panel: LauncherPanel) {
        alignmentGuides?.orderOut(nil)
        let overlay = AlignmentGuideOverlay(
            screen: screen,
            barWidth: LauncherPanel.barWidth(in: screen.visibleFrame),
            windowLevel: NSWindow.Level(rawValue: panel.level.rawValue - 1)
        )
        alignmentGuides = overlay
        overlay.orderFrontRegardless()
    }

    private func move(to mouse: NSPoint) {
        guard let panel, var state = drag else { return }
        if let screen = ScreenGeometry.screen(containing: mouse), screen != state.screen {
            state.screen = screen
            showAlignmentGuides(on: screen, panel: panel)
        }
        let proposed = NSPoint(x: mouse.x + state.offset.x, y: mouse.y + state.offset.y)
        let placement = panel.place(at: proposed, in: state.screen.visibleFrame, snap: true)
        if (placement.snappedHorizontally && !state.snappedHorizontally)
            || (placement.snappedVertically && !state.snappedVertically) {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        state.snappedHorizontally = placement.snappedHorizontally
        state.snappedVertically = placement.snappedVertically
        drag = state
        alignmentGuides?.update(horizontalSnap: state.snappedHorizontally, verticalSnap: state.snappedVertically)
    }

    private func finish(save: Bool, restoreFocus: Bool) {
        guard let state = drag else { return }
        if save, let panel {
            panel.commitPosition(LauncherPosition(topCenter: panel.currentTopCenter, in: state.screen.visibleFrame))
        }
        alignmentGuides?.orderOut(nil)
        alignmentGuides = nil
        drag = nil
        if restoreFocus {
            panel?.restoreFocusAfterDrag()
        }
    }
}
