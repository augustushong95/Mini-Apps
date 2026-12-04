import SwiftUI

/// Draws Mochi into a SwiftUI `Canvas` from the same geometry, colours and
/// layering as the Core Animation `PetLayerView`, for games that place Mochi
/// every frame. Looping animations (blinks, trembling, flowing tears) are the
/// layer view's; here every part is drawn as a still.
enum PetCanvasRenderer {
    /// Draws Mochi in a square of side `size` whose bottom centre (where
    /// Mochi sits) is at `foot`. `squash` < 1 squashes, > 1 stretches.
    static func draw(
        _ pose: PetPose, in context: GraphicsContext, foot: CGPoint, size: CGFloat, squash: CGFloat = 1
    ) {
        let s = size
        let layout = PetGeometry.layout(for: pose, size: s)
        var ctx = context
        // Canvas is y-down; Mochi's geometry is y-up. Flip around the foot.
        ctx.translateBy(x: foot.x, y: foot.y)
        ctx.scaleBy(x: 1 / sqrt(squash), y: -squash)
        ctx.translateBy(x: -layout.pivot.x, y: -layout.pivot.y)

        let w = layout.bodyWidth
        let h = layout.bodyHeight
        let top = layout.base + h
        let pale = clamp(pose.paleness)

        // Ground: shadow, glow, puddle.
        fillOval(ctx, layout.shadowRect, colors: [.black.opacity(0.16), .black.opacity(0)], locations: [0, 1])
        if pose.accessories.contains(.glow) {
            let glow = Color(Palette.glow)
            fillOval(ctx, PetGeometry.glowRect(layout), colors: [glow.opacity(0.55), glow.opacity(0.22), glow.opacity(0)], locations: [0, 0.5, 1])
        }
        if pose.accessories.contains(.puddle) {
            let puddle = Path(PetGeometry.puddle(layout))
            ctx.fill(puddle, with: .color(Color(Palette.puddle)))
            ctx.stroke(puddle, with: .color(Color(Palette.tearDeep).opacity(0.45)), lineWidth: s * 0.004)
        }

        // Sprout behind the body.
        let sprout = PetGeometry.sprout(stage: pose.stage, droop: pose.leafDroop, size: s)
        var sproutCtx = ctx
        sproutCtx.translateBy(x: layout.crown.x, y: layout.crown.y - s * 0.018)
        sproutCtx.rotate(by: .radians(Double(layout.sproutRotation)))
        sproutCtx.stroke(Path(sprout.stem), with: .color(Color(Palette.leafDark)),
                         style: StrokeStyle(lineWidth: sprout.stemWidth, lineCap: .round, lineJoin: .round))
        let wilt = CGFloat(max(pale * 0.8, clamp(pose.leafDroop) * 0.35))
        sproutCtx.fill(Path(sprout.leaves), with: .color(Color(Palette.leaf.mixed(with: Palette.leafWilted, wilt))))
        sproutCtx.stroke(Path(sprout.veins), with: .color(Color(Palette.leafVein).opacity(0.9)),
                         style: StrokeStyle(lineWidth: sprout.veinWidth, lineCap: .round, lineJoin: .round))
        if let bud = sprout.bud { sproutCtx.fill(Path(bud), with: .color(Color(Palette.bud).opacity(sprout.budPale ? 0.55 : 1))) }
        if let petals = sprout.petals { sproutCtx.fill(Path(petals), with: .color(Color(sprout.golden ? Palette.petalGold : Palette.petal))) }
        if let center = sprout.flowerCenter { sproutCtx.fill(Path(center), with: .color(Color(Palette.petalCenter))) }
        if let sparkles = sprout.sparkles { sproutCtx.fill(Path(sparkles), with: .color(Color(Palette.sparkle))) }

        // Body: base colour, soft top light, low shade, outline, gloss.
        let tints = Palette.body(paleness: pose.paleness, gloom: pose.gloom, flush: pose.flush)
        let body = Path(layout.body)
        ctx.fill(body, with: .color(Color(tints.bottom)))
        let glowTop = Color(tints.top)
        fillOval(ctx, CGRect(x: layout.centerX - w * 0.04 - w * 0.42, y: layout.base + h * 0.6 - h * 0.37, width: w * 0.84, height: h * 0.74),
                 colors: [glowTop, glowTop.opacity(0.75), glowTop.opacity(0)], locations: [0, 0.55, 1])
        let shade = Color(Palette.mochiOutline)
        fillOval(ctx, CGRect(x: layout.centerX + w * 0.16 - w * 0.35, y: layout.base + h * 0.2 - h * 0.21, width: w * 0.7, height: h * 0.42),
                 colors: [shade.opacity(0.3), shade.opacity(0.12), shade.opacity(0)], locations: [0, 0.55, 1])
        ctx.stroke(body, with: .color(Color(Palette.mochiOutline).opacity(0.72)), lineWidth: s * 0.013)
        ctx.fill(Path(layout.highlight), with: .color(.white.opacity(0.75)))

        // Blush.
        let blush = Color(Palette.blush(tears: pose.tears))
        let blushOpacity = clamp(pose.blush) * (1 - pale * 0.6)
        for center in layout.blushCenters {
            let rect = CGRect(x: center.x - layout.blushSize.width / 2, y: center.y - layout.blushSize.height / 2,
                              width: layout.blushSize.width, height: layout.blushSize.height)
            var cheek = ctx
            cheek.opacity = blushOpacity
            fillOval(cheek, rect, colors: [blush.opacity(0.75), blush.opacity(0)], locations: [0, 1])
        }

        // Eyes.
        let ink = Color(Palette.ink)
        let welling = pose.tears >= PetPose.tearsWell
        for (center, shape) in zip(layout.eyeCenters, PetGeometry.eyeShapes(for: pose.eyes)) {
            var eye = ctx
            eye.translateBy(x: center.x, y: center.y)
            if shape.isStroked {
                let width = PetGeometry.eyeStrokeWidth(size: layout.eyeSize) * (shape == .spiral ? 0.5 : 1)
                let join: CGLineJoin = if case .chevron = shape { .round } else { .miter }
                eye.stroke(Path(PetGeometry.eyeStroke(shape, size: layout.eyeSize)), with: .color(ink),
                           style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: join))
                continue
            }
            let openness = shape == .glossy ? max(0.6, pose.eyeOpenness) : pose.eyeOpenness
            let irisColor = shape == .heart ? Color(Palette.heartEye) : ink
            eye.fill(Path(PetGeometry.eyeFill(shape, size: layout.eyeSize, openness: max(openness, 0.12))), with: .color(irisColor))
            if welling, shape.hasShine {
                eye.fill(Path(PetGeometry.tearWell(eyeSize: layout.eyeSize)), with: .color(Color(Palette.tear).opacity(0.9)))
            }
            if shape.hasShine, openness > 0.3 {
                eye.fill(Path(PetGeometry.shine(shape, size: layout.eyeSize, openness: openness, gaze: pose.gaze)), with: .color(.white))
            }
        }

        // Tears.
        if pose.tears >= PetPose.tearsStream {
            for right in [false, true] {
                let stream = Path(PetGeometry.tearStream(layout, right: right))
                ctx.fill(stream, with: .color(Color(Palette.tear).opacity(0.82)))
                ctx.stroke(stream, with: .color(.white.opacity(0.55)), lineWidth: s * 0.004)
            }
        } else if pose.tears >= PetPose.tearsFall {
            for right in [false, true] {
                var tear = ctx
                let center = PetGeometry.cheekTearCenter(layout, right: right)
                tear.translateBy(x: center.x, y: center.y)
                let drop = Path(PetGeometry.tearDrop(radius: s * 0.021))
                tear.fill(drop, with: .color(Color(Palette.tear)))
                tear.stroke(drop, with: .color(.white.opacity(0.85)), lineWidth: s * 0.004)
            }
        }

        // Brows.
        for (index, center) in layout.browCenters.enumerated() {
            guard let brow = PetGeometry.brow(pose.brows, eyeSize: layout.eyeSize, right: index == 1) else { continue }
            var browCtx = ctx
            browCtx.translateBy(x: center.x, y: center.y)
            browCtx.stroke(Path(brow), with: .color(ink),
                           style: StrokeStyle(lineWidth: PetGeometry.browWidth(eyeSize: layout.eyeSize), lineCap: .round))
        }

        // Mouth (hidden while the thermometer is in, as on screen).
        if !pose.accessories.contains(.thermometer) || pose.mouth == .wobble {
            var mouth = ctx
            mouth.translateBy(x: layout.mouthCenter.x, y: layout.mouthCenter.y)
            let shapes = PetGeometry.mouth(pose.mouth, width: layout.mouthWidth)
            if let fill = shapes.fill { mouth.fill(Path(fill), with: .color(ink)) }
            if let teeth = shapes.teeth { mouth.fill(Path(teeth), with: .color(Color(Palette.teeth))) }
            if let tongue = shapes.tongue { mouth.fill(Path(tongue), with: .color(Color(Palette.tongue))) }
            if let stroke = shapes.stroke {
                mouth.stroke(Path(stroke), with: .color(ink),
                             style: StrokeStyle(lineWidth: PetGeometry.mouthStrokeWidth(width: layout.mouthWidth), lineCap: .round, lineJoin: .round))
            }
        }

        // Accessories.
        if pose.accessories.contains(.sweat) {
            var sweat = ctx
            sweat.translateBy(x: layout.centerX + w * 0.37, y: layout.base + h * 0.78)
            let drop = Path(PetGeometry.sweatDrop(radius: s * 0.028))
            sweat.fill(drop, with: .color(Color(Palette.sweat)))
            sweat.stroke(drop, with: .color(.white.opacity(0.8)), lineWidth: s * 0.006)
        }
        if pose.accessories.contains(.thermometer) {
            var thermo = ctx
            thermo.translateBy(x: layout.mouthCenter.x + layout.mouthWidth * 0.1, y: layout.mouthCenter.y)
            thermo.rotate(by: .radians(-0.32))
            let parts = PetGeometry.thermometer(length: s * 0.15)
            thermo.fill(Path(parts.stick), with: .color(.white))
            thermo.stroke(Path(parts.stick), with: .color(Color(Palette.thermometerStick)), lineWidth: s * 0.006)
            thermo.fill(Path(parts.bulb), with: .color(Color(Palette.thermometerBulb)))
        }
        if pose.accessories.contains(.crown) {
            var crown = ctx
            crown.translateBy(x: layout.centerX - w * 0.2, y: top - h * 0.1)
            crown.rotate(by: .radians(0.26))
            let parts = PetGeometry.crown(width: s * 0.17)
            crown.fill(Path(parts.band), with: .color(Color(Palette.gold)))
            crown.stroke(Path(parts.band), with: .color(Color(Palette.goldDark)), style: StrokeStyle(lineWidth: s * 0.008, lineJoin: .round))
            crown.fill(Path(parts.jewels), with: .color(Color(Palette.crownJewel)))
        }
        if pose.accessories.contains(.sparkles) {
            let spots = [
                CGPoint(x: layout.centerX - w * 0.6, y: top - h * 0.1),
                CGPoint(x: layout.centerX + w * 0.62, y: top - h * 0.25),
                CGPoint(x: layout.centerX + w * 0.5, y: top + h * 0.22),
            ]
            for (index, spot) in spots.enumerated() {
                var sparkle = ctx
                sparkle.translateBy(x: spot.x, y: spot.y)
                sparkle.fill(Path(PetGeometry.sparkle(radius: s * [0.045, 0.035, 0.028][index])), with: .color(Color(Palette.gold)))
            }
        }
        if pose.accessories.contains(.painMarks) {
            var pain = ctx
            let center = PetGeometry.painMarksCenter(layout)
            pain.translateBy(x: center.x, y: center.y)
            pain.stroke(Path(PetGeometry.painMarks(size: s * 0.075)), with: .color(Color(Palette.pain)),
                        style: StrokeStyle(lineWidth: s * 0.011, lineCap: .round, lineJoin: .round))
        }
        if pose.accessories.contains(.rainCloud) {
            var cloud = ctx
            let center = PetGeometry.rainCloudCenter(layout)
            let cloudWidth = s * 0.26
            cloud.translateBy(x: center.x, y: center.y)
            for (index, x) in [-0.3, -0.08, 0.14, 0.34].enumerated() {
                var drop = cloud
                drop.translateBy(x: cloudWidth * x, y: -cloudWidth * 0.24 - s * 0.05 * CGFloat(index % 2))
                drop.stroke(Path(PetGeometry.raindrop(length: s * 0.035)), with: .color(Color(Palette.rain)),
                            style: StrokeStyle(lineWidth: s * 0.008, lineCap: .round))
            }
            let shape = Path(PetGeometry.rainCloud(width: cloudWidth))
            cloud.fill(shape, with: .color(Color(Palette.rainCloud)))
            cloud.stroke(shape, with: .color(Color(Palette.rainCloudDark)), lineWidth: s * 0.004)
        }
        if pose.accessories.contains(.zzz) {
            let spots = [
                CGPoint(x: layout.centerX + w * 0.42, y: top + h * 0.02),
                CGPoint(x: layout.centerX + w * 0.56, y: top + h * 0.26),
                CGPoint(x: layout.centerX + w * 0.68, y: top + h * 0.52),
            ]
            for (index, spot) in spots.enumerated() {
                var z = ctx
                z.translateBy(x: spot.x, y: spot.y)
                z.opacity = [0.5, 0.75, 1][index]
                let zSize = s * [0.045, 0.06, 0.075][index]
                z.stroke(Path(PetGeometry.zGlyph(size: zSize)), with: .color(Color(Palette.fxDreamy)),
                         style: StrokeStyle(lineWidth: zSize * 0.2, lineCap: .round, lineJoin: .round))
            }
        }
    }

    /// Fills an oval with a radial gradient stretched to the oval, like a
    /// radial `CAGradientLayer` filling its bounds.
    private static func fillOval(_ context: GraphicsContext, _ rect: CGRect, colors: [Color], locations: [CGFloat]) {
        guard rect.width > 0, rect.height > 0 else { return }
        var ctx = context
        ctx.translateBy(x: rect.midX, y: rect.midY)
        ctx.scaleBy(x: 1, y: rect.height / rect.width)
        let radius = rect.width / 2
        let stops = zip(colors, locations).map { Gradient.Stop(color: $0, location: $1) }
        ctx.fill(Path(ellipseIn: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2)),
                 with: .radialGradient(Gradient(stops: stops), center: .zero, startRadius: 0, endRadius: radius))
    }
}
