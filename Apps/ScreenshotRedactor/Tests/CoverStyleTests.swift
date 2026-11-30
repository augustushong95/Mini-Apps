import CoreGraphics
import Foundation
import Testing
@testable import ScreenshotRedactor

/// Blur, mosaic and patchwork must hide exactly as well as a solid box:
/// what's drawn inside a covered area may not depend on what was there.
@Suite nonisolated struct CoverStyleTests {
    static let box = RedactionBox(
        id: UUID(uuidString: "0C4E2B7A-9D31-4F86-A2B5-3E61C8D74F10")!,
        rect: CGRect(x: 40, y: 30, width: 220, height: 40),
        label: "Secret", category: .secret, detector: .apiKeys, source: .detected
    )

    /// A page with text around the box, and `inside` drawn only within it.
    private func page(alpha: Bool = false, inside: (CGContext) -> Void) -> CGImage {
        let width = 320, height = 120
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: (alpha ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast).rawValue)!
        context.setFillColor(CGColor(srgbRed: 0.96, green: 0.97, blue: 1, alpha: alpha ? 0.5 : 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        // Text-like marks outside the box.
        context.setFillColor(CGColor(srgbRed: 0.1, green: 0.1, blue: 0.2, alpha: 1))
        for x in stride(from: 6, to: 300, by: 18) { context.fill(CGRect(x: x, y: 100, width: 12, height: 8)) }
        context.fill(CGRect(x: 4, y: 52, width: 30, height: 10))
        // Inside the box (Core Graphics rect for the box's top-left rect).
        context.saveGState()
        context.clip(to: BoxGeometry.cgRect(fromTopLeft: Self.box.rect, imageHeight: CGFloat(height)))
        inside(context)
        context.restoreGState()
        return context.makeImage()!
    }

    private func pixels(_ image: CGImage) -> [UInt8] {
        var data = [UInt8](repeating: 0, count: image.width * image.height * 4)
        data.withUnsafeMutableBytes { buffer in
            let context = CGContext(data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        return data
    }

    @Test(arguments: CoverStyle.allCases)
    func nothingFromUnderneathSurvives(_ cover: CoverStyle) throws {
        let secretA = page { context in
            context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
            for x in stride(from: 44, to: 250, by: 14) { context.fill(CGRect(x: x, y: 60, width: 10, height: 16)) }
        }
        let secretB = page { context in
            context.setFillColor(CGColor(srgbRed: 0.9, green: 0.1, blue: 0.1, alpha: 1))
            context.fill(CGRect(x: 40, y: 50, width: 220, height: 40))
            context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 0, alpha: 1))
            context.fillEllipse(in: CGRect(x: 120, y: 55, width: 30, height: 30))
        }
        #expect(pixels(secretA) != pixels(secretB))
        let style = RenderStyle(cover: cover, color: .black, showsLabels: false)
        let a = try #require(RedactionRenderer.render(secretA, boxes: [Self.box], style: style, scale: 2))
        let b = try #require(RedactionRenderer.render(secretB, boxes: [Self.box], style: style, scale: 2))
        #expect(pixels(a) == pixels(b), "\(cover): the covered image must not depend on what was under the box")
    }

    @Test(arguments: CoverStyle.allCases)
    func coversAreOpaqueEvenOverTransparency(_ cover: CoverStyle) throws {
        let source = page(alpha: true) { _ in }
        let output = try #require(RedactionRenderer.render(source, boxes: [Self.box], style: RenderStyle(cover: cover), scale: 2))
        let data = pixels(output)
        for y in Int(Self.box.rect.minY)..<Int(Self.box.rect.maxY) {
            for x in Int(Self.box.rect.minX)..<Int(Self.box.rect.maxX) {
                let alpha = data[(y * output.width + x) * 4 + 3]
                #expect(alpha == 255, "\(cover) at \(x),\(y)")
                if alpha != 255 { return }
            }
        }
    }

    @Test(arguments: [CoverStyle.blur, .mosaic, .patchwork])
    func softerStylesAreTexturedAndStable(_ cover: CoverStyle) throws {
        let source = page { _ in }
        let style = RenderStyle(cover: cover)
        let first = try #require(RedactionRenderer.render(source, boxes: [Self.box], style: style, scale: 2))
        let second = try #require(RedactionRenderer.render(source, boxes: [Self.box], style: style, scale: 2))
        #expect(pixels(first) == pixels(second), "The same box looks the same every time")
        let data = pixels(first)
        var colors = Set<UInt32>()
        for y in Int(Self.box.rect.minY)..<Int(Self.box.rect.maxY) {
            for x in Int(Self.box.rect.minX)..<Int(Self.box.rect.maxX) {
                let offset = (y * first.width + x) * 4
                colors.insert(UInt32(data[offset]) << 16 | UInt32(data[offset + 1]) << 8 | UInt32(data[offset + 2]))
            }
        }
        #expect(colors.count >= 3, "\(cover) should look like more than a flat box")
    }

    @Test func coverColoursComeFromAroundTheBox() {
        let source = page { context in
            context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 400, height: 400))
        }
        let colors = CoverPainter.surroundings(of: Self.box.rect, in: source)
        #expect(colors.background.luminance > 0.9, "The red inside the box isn't used")
        #expect(colors.ink.luminance < 0.4)
    }

    @Test func randomnessIsSeededByTheBox() {
        var a = SeededRandom(Self.box.id), b = SeededRandom(Self.box.id), c = SeededRandom(UUID())
        let first = (0..<5).map { _ in a.nextUInt64() }
        #expect(first == (0..<5).map { _ in b.nextUInt64() })
        #expect(first != (0..<5).map { _ in c.nextUInt64() })
    }
}
