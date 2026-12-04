import AppKit
import Foundation
import Testing
import MenuBarKit

/// Panel placement rules for the floating panel and bubbles. Uses the real
/// screen of this Mac; assertions are written against whichever screen the
/// anchor lands on.
struct PanelPlacementTests {
    /// The screen the test anchor is on, and the panel size used below.
    private var screen: NSScreen { NSScreen.main ?? NSScreen.screens[0] }
    private var visible: NSRect { screen.visibleFrame }
    private let size = NSSize(width: 360, height: 480)

    private func anchor(x: CGFloat, y: CGFloat) -> NSRect {
        NSRect(x: x, y: y, width: 84, height: 92)
    }

    private func assertFullyVisible(_ origin: NSPoint, _ message: Comment) {
        #expect(origin.x >= visible.minX + 8, message)
        #expect(origin.y >= visible.minY + 8, message)
        #expect(origin.x + size.width <= visible.maxX - 8, message)
        #expect(origin.y + size.height <= visible.maxY - 8, message)
    }

    /// An anchor on the left half of the screen gets the panel on its right.
    @Test func leftAnchorShowsPanelOnTheRight() {
        let anchor = anchor(x: visible.minX + 40, y: visible.midY - 46)
        let origin = PanelPlacement.beside(anchor, size: size, gap: 6)
        #expect(origin.x >= anchor.maxX, "left-half anchor, panel on the right")
        assertFullyVisible(origin, "panel fully on screen")
    }

    /// An anchor on the right half gets the panel on its left.
    @Test func rightAnchorShowsPanelOnTheLeft() {
        let anchor = anchor(x: visible.maxX - 40 - 84, y: visible.midY - 46)
        let origin = PanelPlacement.beside(anchor, size: size, gap: 6)
        #expect(origin.x + size.width <= anchor.minX, "right-half anchor, panel on the left")
        assertFullyVisible(origin, "panel fully on screen")
    }

    /// A bottom-half anchor gets the panel's bottom edge at eye level.
    @Test func bottomAnchorAlignsPanelBottomToEyeLevel() {
        let anchor = anchor(x: visible.midX - 42, y: visible.minY + 60)
        let eyeLevel = anchor.minY + anchor.height * 0.55
        let origin = PanelPlacement.beside(anchor, size: size, gap: 6, eyeLevel: eyeLevel)
        #expect(origin.y == eyeLevel, "bottom edge at eye level")
        assertFullyVisible(origin, "panel fully on screen")
    }

    /// A top-half anchor gets the panel's top edge at eye level.
    @Test func topAnchorAlignsPanelTopToEyeLevel() {
        let anchor = anchor(x: visible.midX - 42, y: visible.maxY - 60 - 92)
        let eyeLevel = anchor.minY + anchor.height * 0.55
        let origin = PanelPlacement.beside(anchor, size: size, gap: 6, eyeLevel: eyeLevel)
        #expect(origin.y + size.height == eyeLevel, "top edge at eye level")
        assertFullyVisible(origin, "panel fully on screen")
    }

    /// A bottom-corner anchor still gets a fully visible panel.
    @Test func cornerAnchorStaysOnScreen() {
        let anchor = anchor(x: visible.maxX - 84, y: visible.minY)
        let origin = PanelPlacement.beside(anchor, size: size, gap: 6, eyeLevel: anchor.minY + anchor.height * 0.55)
        assertFullyVisible(origin, "corner anchor, panel fully on screen")
    }

    /// Below an anchor (the menu bar), the panel hangs off the anchor's
    /// bottom edge and stays on screen.
    @Test func belowHangsOffTheAnchor() {
        // A real status item's bottom edge is the menu bar's bottom, about
        // 24pt below the visible frame's top.
        let anchor = NSRect(x: visible.maxX - 200, y: visible.maxY - 24, width: 24, height: 24)
        let origin = PanelPlacement.below(anchor, size: size, gap: 6)
        #expect(origin.y + size.height == anchor.minY - 6, "panel hangs just below the anchor")
        assertFullyVisible(origin, "panel fully on screen")
    }
}
