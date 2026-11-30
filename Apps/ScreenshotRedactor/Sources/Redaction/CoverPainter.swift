import CoreGraphics
import CoreImage
import Foundation

/// How covered areas look. Every style fully replaces the pixels under the
/// box; none of them is made from those pixels.
nonisolated enum CoverStyle: String, CaseIterable, Codable, Sendable {
    /// A filled box in one colour.
    case solid
    /// Looks like blurred text.
    case blur
    /// Looks like pixelated text.
    case mosaic
    /// Patchwork (쪽무늬, like jogakbo): coloured patches with fine seams.
    case patchwork

    var title: String {
        switch self {
        case .solid: "Solid"
        case .blur: "Blur"
        case .mosaic: "Mosaic"
        case .patchwork: "Patchwork"
        }
    }

    var symbolName: String {
        switch self {
        case .solid: "rectangle.fill"
        case .blur: "aqi.medium"
        case .mosaic: "square.grid.3x3.fill"
        case .patchwork: "square.split.2x2.fill"
        }
    }
}

/// Paints the covers for the softer styles.
///
/// A real blur or mosaic is computed from the text underneath, and both can
/// be reversed (pixelated text especially). These are drawn from scratch
/// instead: random "word shapes" in the colours found *around* the box,
/// then blurred or pixelated. They look the same as the real thing but
/// hold nothing from underneath. The randomness is seeded by the box's id,
/// so a cover looks the same every time it's drawn.
nonisolated enum CoverPainter {
    struct RGB: Equatable, Sendable {
        var r: CGFloat, g: CGFloat, b: CGFloat

        var cgColor: CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: 1) }
        var luminance: CGFloat { 0.2126 * r + 0.7152 * g + 0.0722 * b }

        func distance(to other: RGB) -> CGFloat {
            max(abs(r - other.r), abs(g - other.g), abs(b - other.b))
        }

        func mixed(with other: RGB, _ amount: CGFloat) -> RGB {
            RGB(r: r + (other.r - r) * amount, g: g + (other.g - g) * amount, b: b + (other.b - b) * amount)
        }

        init(r: CGFloat, g: CGFloat, b: CGFloat) {
            self.r = r; self.g = g; self.b = b
        }

        init(hex: UInt32) {
            r = CGFloat((hex >> 16) & 0xFF) / 255
            g = CGFloat((hex >> 8) & 0xFF) / 255
            b = CGFloat(hex & 0xFF) / 255
        }
    }

    /// What the cover imitates.
    struct Content {
        /// The height of the hidden text line in pixels, if known.
        var lineHeight: CGFloat?
        /// A face: a soft head shape instead of words.
        var isFace = false
        /// Pixels per point of the image (2 on Retina).
        var scale: CGFloat = 2

        /// Distance between rows of fake text.
        var rowPitch: CGFloat {
            if let lineHeight, lineHeight > 0 { return lineHeight * 1.45 }
            return 26 * max(scale, 1)
        }
    }

    /// The opaque image that replaces `rect` (image pixels, top-left
    /// origin) for `box`, or nil for `.solid`, which is filled directly.
    static func cover(for rect: CGRect, box: RedactionBox, in image: CGImage, style: CoverStyle, scale: CGFloat) -> CGImage? {
        let content = Content(lineHeight: box.lineHeight, isFace: box.category == .face, scale: scale)
        return cover(for: rect, id: box.id, in: image, style: style, content: content)
    }

    static func cover(for rect: CGRect, id: UUID, in image: CGImage, style: CoverStyle, content: Content) -> CGImage? {
        guard style != .solid else { return nil }
        let width = Int(rect.width.rounded()), height = Int(rect.height.rounded())
        guard width > 0, height > 0 else { return nil }
        let colors = surroundings(of: rect, in: image)
        var random = SeededRandom(id)
        switch style {
        case .solid: return nil
        case .blur: return blurred(width: width, height: height, colors: colors, content: content, random: &random)
        case .mosaic: return pixelated(width: width, height: height, colors: colors, content: content, random: &random)
        case .patchwork: return patchwork(width: width, height: height, background: colors.background, content: content, random: &random)
        }
    }

    // MARK: Colours around the box

    /// The background and text colours just *outside* `rect`: the most
    /// common colour in a ring around it, and the average of what clearly
    /// differs from it. With no text nearby, a grey that reads on the
    /// background stands in.
    static func surroundings(of rect: CGRect, in image: CGImage) -> (background: RGB, ink: RGB) {
        let ringWidth = max(4, rect.height * 0.3)
        let outer = rect.insetBy(dx: -ringWidth, dy: -ringWidth).intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height)).integral
        let fallback = (background: RGB(r: 1, g: 1, b: 1), ink: RGB(r: 0.25, g: 0.25, b: 0.27))
        guard !outer.isNull, outer.width > 0, outer.height > 0, let crop = image.cropping(to: outer),
              let pixels = PixelBuffer(image: crop)
        else { return fallback }

        let inner = rect.offsetBy(dx: -outer.minX, dy: -outer.minY)
        var counts: [Int: Int] = [:]
        var ring: [(Int, Int, Int)] = []
        let step = max(1, Int(max(outer.width, outer.height) / 400))
        var y = 0
        while y < pixels.height {
            var x = 0
            while x < pixels.width {
                if !inner.contains(CGPoint(x: CGFloat(x) + 0.5, y: CGFloat(y) + 0.5)) {
                    let (r, g, b) = pixels.rgb(x, y)
                    ring.append((Int(r), Int(g), Int(b)))
                    counts[(Int(r) >> 4) << 8 | (Int(g) >> 4) << 4 | (Int(b) >> 4), default: 0] += 1
                }
                x += step
            }
            y += step
        }
        guard let mode = counts.max(by: { $0.value < $1.value })?.key else { return fallback }
        let background = RGB(
            r: CGFloat(((mode >> 8) & 0xF) << 4 | 8) / 255,
            g: CGFloat(((mode >> 4) & 0xF) << 4 | 8) / 255,
            b: CGFloat((mode & 0xF) << 4 | 8) / 255
        )
        let different = ring.filter { pixel in
            RGB(r: CGFloat(pixel.0) / 255, g: CGFloat(pixel.1) / 255, b: CGFloat(pixel.2) / 255).distance(to: background) > 0.3
        }
        let ink: RGB
        if different.count * 30 >= ring.count, !different.isEmpty {
            let n = CGFloat(different.count)
            ink = RGB(
                r: CGFloat(different.reduce(0) { $0 + $1.0 }) / 255 / n,
                g: CGFloat(different.reduce(0) { $0 + $1.1 }) / 255 / n,
                b: CGFloat(different.reduce(0) { $0 + $1.2 }) / 255 / n
            )
        } else {
            ink = background.luminance > 0.5 ? RGB(r: 0.3, g: 0.3, b: 0.32) : RGB(r: 0.78, g: 0.78, b: 0.8)
        }
        return (background, ink)
    }

    // MARK: Decoy text and faces

    /// What the blur and mosaic are made from: rows of rounded bars shaped
    /// like words in `ink` on `background`, or a soft head shape for a face.
    private static func decoy(width: Int, height: Int, colors: (background: RGB, ink: RGB), content: Content, random: inout SeededRandom) -> CGImage? {
        guard let context = bitmap(width: width, height: height) else { return nil }
        context.setFillColor(colors.background.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let w = CGFloat(width), h = CGFloat(height)

        if content.isFace {
            let skin = colors.ink.mixed(with: colors.background, 0.55)
            let hair = colors.ink.mixed(with: colors.background, 0.2)
            context.setFillColor(skin.cgColor)
            context.fillEllipse(in: CGRect(x: w * 0.2, y: h * 0.12, width: w * 0.6, height: h * 0.72))
            context.setFillColor(hair.cgColor)
            context.fillEllipse(in: CGRect(x: w * 0.18, y: h * 0.5, width: w * 0.64, height: h * 0.42))
            context.setFillColor(colors.ink.mixed(with: colors.background, 0.4).cgColor)
            context.fillEllipse(in: CGRect(x: w * 0.05, y: -h * 0.35, width: w * 0.9, height: h * 0.5))
            return context.makeImage()
        }

        let rows = max(1, Int((h / content.rowPitch).rounded()))
        let rowHeight = h / CGFloat(rows)
        let barHeight = max(2, min(rowHeight * 0.46, (content.lineHeight ?? rowHeight) * 0.5))
        let margin = barHeight * 0.3
        context.setFillColor(colors.ink.mixed(with: colors.background, 0.1).cgColor)
        for row in 0..<rows {
            let centerY = CGFloat(row) * rowHeight + rowHeight / 2
            var x = margin
            while x < w - margin {
                var wordWidth = barHeight * random.next(in: 1.4...5.5)
                if x + wordWidth > w - margin { wordWidth = w - margin - x }
                guard wordWidth >= barHeight * 0.5 else { break }
                let bar = CGRect(x: x, y: centerY - barHeight / 2, width: wordWidth, height: barHeight)
                context.addPath(CGPath(roundedRect: bar, cornerWidth: barHeight * 0.3, cornerHeight: barHeight * 0.3, transform: nil))
                context.fillPath()
                x += wordWidth + barHeight * random.next(in: 0.35...0.7)
            }
        }
        return context.makeImage()
    }

    private static func blurred(width: Int, height: Int, colors: (background: RGB, ink: RGB), content: Content, random: inout SeededRandom) -> CGImage? {
        guard let decoy = decoy(width: width, height: height, colors: colors, content: content, random: &random) else { return nil }
        let rows = max(1, (CGFloat(height) / content.rowPitch).rounded())
        let radius = content.isFace
            ? max(2, CGFloat(min(width, height)) * 0.1)
            : max(1.5, CGFloat(height) / rows * 0.22)
        let input = CIImage(cgImage: decoy)
        let output = input.clampedToExtent()
            .applyingGaussianBlur(sigma: radius)
            .cropped(to: input.extent)
        return ciContext.createCGImage(output, from: input.extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
    }

    private static func pixelated(width: Int, height: Int, colors: (background: RGB, ink: RGB), content: Content, random: inout SeededRandom) -> CGImage? {
        let rows = max(1, (CGFloat(height) / content.rowPitch).rounded())
        let tile = content.isFace
            ? max(4, min(width, height) / 9)
            : max(3, Int((CGFloat(height) / rows / 2.8).rounded()))
        let columns = max(1, Int(ceil(CGFloat(width) / CGFloat(tile))))
        let tileRows = max(1, Int(ceil(CGFloat(height) / CGFloat(tile))))
        let paddedWidth = columns * tile, paddedHeight = tileRows * tile
        // Average whole tiles by drawing one pixel per tile, then draw them
        // back with hard edges and keep the part the box needs.
        guard let decoy = decoy(width: paddedWidth, height: paddedHeight, colors: colors, content: content, random: &random),
              let small = bitmap(width: columns, height: tileRows),
              let large = bitmap(width: paddedWidth, height: paddedHeight)
        else { return nil }
        small.interpolationQuality = .high
        small.draw(decoy, in: CGRect(x: 0, y: 0, width: columns, height: tileRows))
        guard let tiles = small.makeImage() else { return nil }
        large.interpolationQuality = .none
        large.draw(tiles, in: CGRect(x: 0, y: 0, width: paddedWidth, height: paddedHeight))
        // `cropping(to:)` counts from the top-left, so tiles start at the box's corner.
        return large.makeImage()?.cropping(to: CGRect(x: 0, y: 0, width: width, height: height))
    }

    // MARK: Patchwork

    /// Traditional patchwork colours, ordered round the colour wheel so
    /// neighbours go together: indigo, teal, leaf green, pine-pollen
    /// yellow, cream, rose, purple, vermilion.
    static let patchworkPalette: [UInt32] = [0x3B5BA5, 0x4FA3A5, 0x9CC27A, 0xE8C468, 0xEDE0C8, 0xD9798B, 0x8E5B9A, 0xC8553D]

    /// Patches with fine seams. A one-line cover becomes strips of varied
    /// widths; taller ones are split both ways. Each cover uses four
    /// neighbouring colours of the palette, so it stays calm.
    private static func patchwork(width: Int, height: Int, background: RGB, content: Content, random: inout SeededRandom) -> CGImage? {
        guard let context = bitmap(width: width, height: height) else { return nil }
        let dark = background.luminance < 0.45
        let seam = dark ? background.mixed(with: RGB(r: 1, g: 1, b: 1), 0.12) : RGB(r: 0.99, g: 0.97, b: 0.93)
        context.setFillColor(seam.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))

        let unit = content.lineHeight ?? 16 * max(content.scale, 1)
        let minimumWidth = max(10, unit * 1.1)
        let minimumHeight = max(10, unit * 0.9)
        var patches: [CGRect] = []
        func split(_ rect: CGRect, depth: Int) {
            let canSplitWide = rect.width >= minimumWidth * 2
            let canSplitTall = rect.height >= minimumHeight * 2
            guard depth < 6, canSplitWide || canSplitTall, depth < 1 || random.next(in: 0...1) < 0.7 else {
                patches.append(rect)
                return
            }
            let vertical = canSplitWide && (!canSplitTall || rect.width / max(rect.height, 1) > random.next(in: 0.8...1.6))
            if vertical {
                let x = rect.minX + (rect.width * random.next(in: 0.3...0.7)).rounded()
                split(CGRect(x: rect.minX, y: rect.minY, width: x - rect.minX, height: rect.height), depth: depth + 1)
                split(CGRect(x: x, y: rect.minY, width: rect.maxX - x, height: rect.height), depth: depth + 1)
            } else {
                let y = rect.minY + (rect.height * random.next(in: 0.3...0.7)).rounded()
                split(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: y - rect.minY), depth: depth + 1)
                split(CGRect(x: rect.minX, y: y, width: rect.width, height: rect.maxY - y), depth: depth + 1)
            }
        }
        split(CGRect(x: 0, y: 0, width: width, height: height), depth: 0)

        let start = Int(random.next(in: 0...0.9999) * CGFloat(patchworkPalette.count))
        let palette = (0..<4).map { patchworkPalette[(start + $0) % patchworkPalette.count] }
        let seamWidth = max(1, (0.75 * max(content.scale, 1)).rounded())
        var previous = -1
        for patch in patches {
            var index = Int(random.next(in: 0...0.9999) * CGFloat(palette.count))
            if index == previous { index = (index + 1) % palette.count }
            previous = index
            var color = RGB(hex: palette[index])
            if dark { color = color.mixed(with: RGB(r: 0, g: 0, b: 0), 0.22) }
            context.setFillColor(color.cgColor)
            context.fill(patch.insetBy(dx: seamWidth / 2, dy: seamWidth / 2))
        }
        return context.makeImage()
    }

    // MARK: Helpers

    private static let ciContext = CIContext(options: [.workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB) as Any, .cacheIntermediates: false])

    private static func bitmap(width: Int, height: Int) -> CGContext? {
        CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }
}

/// A small deterministic random generator (SplitMix64), seeded from a UUID,
/// so each box's cover is the same on every draw.
nonisolated struct SeededRandom {
    private var state: UInt64

    init(_ id: UUID) {
        let bytes = withUnsafeBytes(of: id.uuid) { Array($0) }
        state = bytes.prefix(8).reduce(0) { $0 << 8 | UInt64($1) } ^ bytes.suffix(8).reduce(0) { $0 << 8 | UInt64($1) }
    }

    mutating func nextUInt64() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func next(in range: ClosedRange<CGFloat>) -> CGFloat {
        let unit = CGFloat(nextUInt64() >> 11) / CGFloat(1 << 53)
        return range.lowerBound + (range.upperBound - range.lowerBound) * unit
    }
}
