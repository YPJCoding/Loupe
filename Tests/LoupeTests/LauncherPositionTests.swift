import CoreGraphics
import Foundation
import LoupeCore
import Testing

struct LauncherPositionTests {
    private let screen = CGRect(x: -1440, y: 24, width: 1440, height: 900)
    private let barWidth: CGFloat = 600
    private let minimumHeight: CGFloat = 134

    @Test func defaultTopCenterUsesVisibleFrameOrigin() {
        #expect(LauncherPosition.defaultPosition.topCenter(in: screen) == CGPoint(x: -720, y: 744))
    }

    @Test func positionRoundTripsAcrossScreenOriginsAndSizes() {
        let position = LauncherPosition(topCenter: CGPoint(x: -900, y: 699), in: screen)
        let otherScreen = CGRect(x: 0, y: 40, width: 800, height: 400)
        #expect(position.topCenter(in: screen) == CGPoint(x: -900, y: 699))
        #expect(position.topCenter(in: otherScreen) == CGPoint(x: 300, y: 340))
    }

    @Test func horizontalSnapIncludesTenPointsOnBothSides() {
        for offset: CGFloat in [-10, 10] {
            let result = place(CGPoint(x: -720 + offset, y: 720))
            #expect(result.snappedHorizontally)
            #expect(!result.snappedVertically)
            #expect(result.topCenter == CGPoint(x: -720, y: 720))
        }
        #expect(!place(CGPoint(x: -730.5, y: 720)).snappedHorizontally)
        #expect(!place(CGPoint(x: -709.5, y: 720)).snappedHorizontally)
    }

    @Test func topEdgeSnapIncludesTenPointsOnBothSides() {
        // The default top edge is 744. With a 60pt capsule, its vertical center is 714.
        #expect(!place(CGPoint(x: -760, y: 714)).snappedVertically)
        for offset: CGFloat in [-10, 10] {
            let result = place(CGPoint(x: -760, y: 744 + offset))
            #expect(!result.snappedHorizontally)
            #expect(result.snappedVertically)
            #expect(result.topCenter == CGPoint(x: -760, y: 744))
        }
        #expect(!place(CGPoint(x: -760, y: 733.5)).snappedVertically)
        #expect(!place(CGPoint(x: -760, y: 754.5)).snappedVertically)
    }

    @Test func clampsVisibleCardsToAllScreenEdges() {
        #expect(place(CGPoint(x: -1500, y: -40)).topCenter == CGPoint(x: -1140, y: 158))
        #expect(place(CGPoint(x: 100, y: 1000)).topCenter == CGPoint(x: -300, y: 924))
    }

    @Test func preventsSnapToAnUnreachableVerticalGuide() {
        let smallFrame = CGRect(x: 0, y: 0, width: 300, height: 100)
        let result = LauncherPosition.place(
            CGPoint(x: 150, y: 80), in: smallFrame, barWidth: 268, minimumHeight: 90, snap: true
        )
        #expect(result.topCenter == CGPoint(x: 150, y: 90))
        #expect(result.snappedHorizontally)
        #expect(!result.snappedVertically)
    }

    @Test func restoringPreferenceClampsWithoutSnapping() {
        let proposed = CGPoint(x: -718, y: 743)
        let result = LauncherPosition.place(proposed, in: screen, barWidth: barWidth, minimumHeight: minimumHeight)
        #expect(result.topCenter == proposed)
        #expect(!result.snappedHorizontally && !result.snappedVertically)
    }

    @Test func defendsAgainstNaNInfinityNegativeDimensionsAndZeroFrame() throws {
        let nanResult = place(CGPoint(x: CGFloat.nan, y: CGFloat.infinity))
        #expect(nanResult.topCenter.x.isFinite && nanResult.topCenter.y.isFinite)
        #expect(nanResult.topCenter == LauncherPosition.defaultPosition.topCenter(in: screen))

        let negativeDims = LauncherPosition.place(
            CGPoint(x: -1600, y: -100), in: screen, barWidth: -50, minimumHeight: -20, snap: false
        )
        #expect(negativeDims.topCenter.x >= screen.minX && negativeDims.topCenter.x <= screen.maxX)
        #expect(negativeDims.topCenter.y >= screen.minY && negativeDims.topCenter.y <= screen.maxY)

        let zeroFrame = CGRect(x: 100, y: 200, width: 0, height: 0)
        let fromZero = LauncherPosition(topCenter: CGPoint(x: 100, y: 200), in: zeroFrame)
        #expect(fromZero == LauncherPosition.defaultPosition)

        let fromNull = LauncherPosition(topCenter: CGPoint(x: 100, y: 200), in: .null)
        #expect(fromNull == LauncherPosition.defaultPosition)
        let nullPlacement = LauncherPosition.place(CGPoint(x: 100, y: 200), in: .null, barWidth: barWidth, minimumHeight: minimumHeight)
        #expect(nullPlacement.topCenter.x.isFinite && nullPlacement.topCenter.y.isFinite)
        let infPlacement = LauncherPosition.place(CGPoint(x: 100, y: 200), in: .infinite, barWidth: barWidth, minimumHeight: minimumHeight)
        #expect(infPlacement.topCenter.x.isFinite && infPlacement.topCenter.y.isFinite)

        let dualSnap = place(CGPoint(x: -715, y: 748))
        #expect(dualSnap.snappedHorizontally && dualSnap.snappedVertically)
        #expect(dualSnap.topCenter == CGPoint(x: -720, y: 744))

        let data = try JSONEncoder().encode(fromZero)
        #expect(try JSONDecoder().decode(LauncherPosition.self, from: data) == fromZero)
    }

    private func place(_ point: CGPoint) -> LauncherPosition.Placement {
        LauncherPosition.place(point, in: screen, barWidth: barWidth, minimumHeight: minimumHeight, snap: true)
    }
}
