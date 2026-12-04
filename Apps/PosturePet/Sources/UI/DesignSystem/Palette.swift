import AppKit
import SwiftUI

/// Every colour in the app. Character colours stay the same in light and dark
/// mode (Mochi is Mochi); UI colours adapt.
enum Palette {
    // MARK: Mochi

    static let mochiTop = NSColor(hex: 0xFFF6E8)
    static let mochiBottom = NSColor(hex: 0xFBDCB2)
    static let mochiOutline = NSColor(hex: 0xE0AF82)
    static let mochiPaleTop = NSColor(hex: 0xF5F5EC)
    static let mochiPaleBottom = NSColor(hex: 0xE2E5D3)
    static let ink = NSColor(hex: 0x3B2A26)
    static let blush = NSColor(hex: 0xFF8FA0)
    static let leaf = NSColor(hex: 0x76C779)
    static let leafDark = NSColor(hex: 0x4FA358)
    static let leafVein = NSColor(hex: 0xB9E8B4)
    static let leafWilted = NSColor(hex: 0xBFC77A)
    static let petal = NSColor(hex: 0xFFB2C8)
    static let petalCenter = NSColor(hex: 0xFFD36B)
    static let bud = NSColor(hex: 0xFF9DB8)
    static let petalGold = NSColor(hex: 0xFFC94D)
    static let sparkle = NSColor(hex: 0xFFE08A)
    static let sweat = NSColor(hex: 0x9FD8FF)
    static let gold = NSColor(hex: 0xFFC94D)
    static let goldDark = NSColor(hex: 0xE5A22A)
    static let thermometerBulb = NSColor(hex: 0xFF6B6B)
    static let thermometerStick = NSColor(hex: 0xD9CFC8)
    static let crownJewel = NSColor(hex: 0xFF7D6E)
    static let tongue = NSColor(hex: 0xFF8C96)
    static let teeth = NSColor(hex: 0xFFFCF8)

    // Feelings
    /// Blue-grey: how sadness tints Mochi.
    static let mochiGloomTop = NSColor(hex: 0xEEF1F8)
    static let mochiGloomBottom = NSColor(hex: 0xCFD6E6)
    /// Warm and rosy: how joy tints Mochi.
    static let mochiFlushTop = NSColor(hex: 0xFFF4EC)
    static let mochiFlushBottom = NSColor(hex: 0xFFD3C2)
    /// Cheeks when crying hard.
    static let blushCrying = NSColor(hex: 0xFF5C7A)
    static let tear = NSColor(hex: 0x8FD3FF)
    static let tearDeep = NSColor(hex: 0x5DB7F0)
    static let puddle = NSColor(hex: 0x8FD3FF, alpha: 0.55)
    static let pain = NSColor(hex: 0xFF5A5A)
    static let rainCloud = NSColor(hex: 0x9AA6BC)
    static let rainCloudDark = NSColor(hex: 0x7E8AA3)
    static let rain = NSColor(hex: 0x7DBDF2)
    static let glow = NSColor(hex: 0xFFD66B)
    static let heartEye = NSColor(hex: 0xFF4F7B)

    // Effects
    static let fxHeart = NSColor(hex: 0xFF6F91)
    static let fxDreamy = NSColor(hex: 0x8E86E8)
    static let fxExclaim = NSColor(hex: 0xFF7D6E)
    static let fxPuff = NSColor(hex: 0xF4F1EE, alpha: 0.95)
    static let fxPuffEdge = NSColor(hex: 0xE3DDD7)

    /// Mochi's body colours (top glow, bottom base) for a pose's tints:
    /// sick pallor, sad gloom, joyful flush.
    static func body(paleness: Double, gloom: Double, flush: Double) -> (top: NSColor, bottom: NSColor) {
        var top = mochiTop.mixed(with: mochiPaleTop, CGFloat(clampUnit(paleness)))
        var bottom = mochiBottom.mixed(with: mochiPaleBottom, CGFloat(clampUnit(paleness)))
        if gloom > 0 {
            top = top.mixed(with: mochiGloomTop, CGFloat(clampUnit(gloom)))
            bottom = bottom.mixed(with: mochiGloomBottom, CGFloat(clampUnit(gloom)))
        }
        if flush > 0 {
            top = top.mixed(with: mochiFlushTop, CGFloat(clampUnit(flush)))
            bottom = bottom.mixed(with: mochiFlushBottom, CGFloat(clampUnit(flush)))
        }
        return (top, bottom)
    }

    /// Cheek colour: deepens toward crimson when crying hard.
    static func blush(tears: Double) -> NSColor {
        let amount = max(0, tears - PetPose.tearsFall) / (1 - PetPose.tearsFall)
        return amount > 0 ? blush.mixed(with: blushCrying, CGFloat(amount)) : blush
    }

    private static func clampUnit(_ value: Double) -> Double {
        min(1, max(0, value))
    }

    // MARK: UI

    /// Brand accent: Mochi's leaf, deepened for contrast on light backgrounds.
    static let accent = dynamic(light: 0x3FAE6A, dark: 0x6BD48F)
    static let accentSoft = dynamic(light: 0xE3F5E8, dark: 0x1F3A2A)
    static let coral = dynamic(light: 0xFF7D6E, dark: 0xFF9486)
    static let sun = dynamic(light: 0xF5A623, dark: 0xFFC25C)
    static let sky = dynamic(light: 0x5AA9E6, dark: 0x7CC0F2)
    static let lavender = dynamic(light: 0x8C7AE6, dark: 0xA99BF0)

    static let textPrimary = NSColor.labelColor
    static let textSecondary = NSColor.secondaryLabelColor
    static let cardFill = dynamic(light: 0xFFFFFF, dark: 0x2A2A2E, lightAlpha: 0.72, darkAlpha: 0.7)
    static let cardStroke = dynamic(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.06, darkAlpha: 0.08)
    static let panelSolid = dynamic(light: 0xF7F4EE, dark: 0x1E1E21)

    // MARK: Habitat scenes

    static let daySkyTop = dynamic(light: 0xDDF1FF, dark: 0x243447)
    static let daySkyBottom = dynamic(light: 0xFFF3E2, dark: 0x3A3A4A)
    static let nightSkyTop = NSColor(hex: 0x262B57)
    static let nightSkyBottom = NSColor(hex: 0x4A4C8C)
    static let grass = dynamic(light: 0xCDEAC0, dark: 0x3E5A3C)
    static let grassDark = dynamic(light: 0xB2DDA3, dark: 0x34503A)

    private static func dynamic(
        light: UInt32, dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1
    ) -> NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(hex: dark, alpha: darkAlpha)
                : NSColor(hex: light, alpha: lightAlpha)
        }
    }
}

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha
        )
    }

    /// Linear blend in sRGB, for animating between two colours.
    func mixed(with other: NSColor, _ amount: CGFloat) -> NSColor {
        let t = max(0, min(1, amount))
        guard let a = usingColorSpace(.sRGB), let b = other.usingColorSpace(.sRGB) else { return self }
        return NSColor(
            srgbRed: a.redComponent + (b.redComponent - a.redComponent) * t,
            green: a.greenComponent + (b.greenComponent - a.greenComponent) * t,
            blue: a.blueComponent + (b.blueComponent - a.blueComponent) * t,
            alpha: a.alphaComponent + (b.alphaComponent - a.alphaComponent) * t
        )
    }
}

extension Color {
    init(_ color: NSColor) {
        self.init(nsColor: color)
    }
}
