import SwiftUI
import ProfileCore

/// Draws the spirit: six natures, simple shapes, two small eyes. No arm, no accessory.
/// Shapes are written in units: one unit is about half the width of the body, the ground is near y = 0.68.
struct SpiritPainter {
    let look: SpiritLook
    let time: Double
    let pose: SpiritPose
    /// The small version (bar, history): body and eyes only.
    let isMini: Bool

    private var feeling: SpiritFeeling { pose.feeling }

    private struct Tones {
        let deep: Color, main: Color, light: Color, pale: Color

        init(_ colors: SpiritColors) {
            deep = Color(hex: colors.deep)
            main = Color(hex: colors.main)
            light = Color(hex: colors.light)
            pale = Color(hex: colors.pale)
        }
    }

    private var tones: Tones { Tones(SpiritColors(look.tint)) }

    /// Height of the face and size of the body, for each nature.
    private var build: (face: Double, scale: Double) {
        switch look.nature {
        case .flame: return (0.06, 1)
        case .drop: return (0.10, 1)
        case .sprout: return (0.10, 0.95)
        case .cloud: return (0.10, 1.02)
        case .moon: return (0.02, 1.04)
        case .pebbles: return (0.16, 0.97)
        }
    }

    func draw(in context: GraphicsContext, size: CGSize) {
        let (w, h) = (Double(size.width), Double(size.height))
        guard w > 0, h > 0 else { return }
        let c = tones
        let unit = (isMini ? h / 2.75 : h / 3.5) * (0.10 + 0.90 * pose.growth) * build.scale
        let floats = look.nature == .cloud || look.nature == .moon ? 0.10 : 0
        let ground = h * (isMini ? 0.70 : 0.655)
        let bob = isMini ? 0 : sin(time * 1.25) * h * 0.012 * pose.growth
            - unit * 0.10 * feeling.hop * abs(sin(time * 3.6))
        let centre = ground - unit * floats + bob

        if !isMini { drawGround(context, w, h, unit, ground, c) }

        var body = context
        body.translateBy(x: w / 2, y: centre)
        body.scaleBy(x: unit, y: unit)
        let stretch = 1 + 0.016 * sin(time * 2.2) + feeling.squash
        body.translateBy(x: 0, y: 0.66)
        if !isMini { body.rotate(by: .radians(feeling.tilt)) }
        body.scaleBy(x: 2 - stretch, y: stretch)
        body.translateBy(x: 0, y: -0.66)
        if !isMini, pose.growth > 0.6 { drawSparks(body, c) }
        switch look.nature {
        case .flame: drawFlame(body, c)
        case .drop: drawDrop(body, c)
        case .sprout: drawSprout(body, c)
        case .cloud: drawCloud(body, c)
        case .moon: drawMoon(body, c)
        case .pebbles: drawPebbles(body, c)
        }
        if pose.growth > 0.55 { drawFace(body) }
    }

    // MARK: Around the body

    private func drawGround(
        _ context: GraphicsContext, _ w: Double, _ h: Double, _ unit: Double, _ ground: Double, _ c: Tones
    ) {
        let middle = CGPoint(x: w / 2, y: ground - unit * 0.3)
        let radius = min(unit * 2.5, w / 2, h - ground + unit * 0.3)
        let glow = Gradient(stops: [
            .init(color: c.main.opacity(min(1, 0.39 * feeling.glow)), location: 0),
            .init(color: c.main.opacity(min(1, 0.12 * feeling.glow)), location: 0.45),
            .init(color: c.main.opacity(0), location: 1)
        ])
        context.fill(
            Path(CGRect(x: 0, y: 0, width: w, height: h)),
            with: .radialGradient(glow, center: middle, startRadius: unit * 0.3, endRadius: max(unit * 0.31, radius)))
        var floor = context
        floor.translateBy(x: w / 2, y: ground + unit * (look.nature == .pebbles ? 0.80 : 1.0))
        floor.scaleBy(x: 1 - feeling.hop * 0.12, y: 0.16)
        floor.fill(
            Path(CGRect(x: -unit, y: -unit, width: unit * 2, height: unit * 2)),
            with: .radialGradient(
                Gradient(colors: [c.deep.opacity(0.33), c.deep.opacity(0)]), center: .zero, startRadius: 0,
                endRadius: unit * 0.95))
        guard look.nature == .drop else { return }
        for index in 0..<2 {
            let share = (time * 0.28 + Double(index) * 0.5).truncatingRemainder(dividingBy: 1)
            var ring = floor
            ring.opacity = (1 - share) * 0.4
            ring.stroke(Self.circle(0, 0, unit * (0.45 + share * 0.85)), with: .color(c.deep), lineWidth: 2)
        }
    }

    private func drawSparks(_ context: GraphicsContext, _ c: Tones) {
        if look.nature == .flame {
            for index in 0..<5 {
                let i = Double(index)
                let q = (time * (0.16 + feeling.energy * 0.2) + i * 0.37).truncatingRemainder(dividingBy: 1)
                let x = sin(i * 2.4 + time * 0.5) * 0.75 + (index % 2 == 1 ? 0.16 : -0.16) * q
                var spark = context
                spark.opacity = sin(q * .pi) * 0.75
                spark.fill(
                    Self.ellipse(x, -0.35 - q * 1.75, 0.034 * (1 - q * 0.5), 0.055 * (1 - q * 0.4), 0.3),
                    with: .color(index % 2 == 0 ? c.main : c.light))
            }
        } else if look.nature == .sprout {
            for index in 0..<4 {
                let i = Double(index)
                let q = (time * (0.10 + feeling.energy * 0.1) + i * 0.27).truncatingRemainder(dividingBy: 1)
                var seed = context
                seed.opacity = sin(q * .pi) * 0.7
                seed.fill(Self.circle(sin(i * 2.1 + time * 0.6) * 0.95, 0.5 - q * 1.7, 0.026), with: .color(c.main))
            }
        }
    }

    // MARK: Flame and drop

    private struct Tongue {
        let x: Double, y: Double, radius: Double, height: Double, curl: Double, phase: Double
    }

    private static let tongues = [
        Tongue(x: -0.40, y: 0.10, radius: 0.36, height: 1.02, curl: -0.16, phase: 1.7),
        Tongue(x: 0.42, y: 0.12, radius: 0.34, height: 0.86, curl: 0.18, phase: 3.1),
        Tongue(x: 0, y: 0, radius: 0.66, height: 2.02, curl: 0.16, phase: 0)
    ]

    private func tonguePath(_ tongue: Tongue, _ t: Double, _ k: Double, _ e: Double) -> Path {
        let radius = tongue.radius * k
        let sway = 1 + 0.045 * sin(t * 2.3 + tongue.phase) + e * 0.10
        let height = tongue.height * (k * 0.55 + 0.45 * k * k) * sway
        let shoulder = min(0.46, radius / height)
        let count = 34
        var left: [CGPoint] = []
        var right: [CGPoint] = []
        for index in 0...count {
            let s = pow(Double(index) / Double(count), 1.7)
            let y = tongue.y + tongue.radius - s * height - (tongue.radius - radius) * 0.55
            let curl = tongue.curl * (1.75 - 1.05 * s * s) * (1 + 0.25 * sin(t * 0.9 + tongue.phase))
            let wave = (0.13 + e * 0.06) * sin(t * (1.9 + e * 2) + tongue.phase - s * 3.1)
            let ripple = 0.05 * sin(t * 3.7 + tongue.phase * 2 - s * 6)
            let shift = pow(s, 1.7) * (curl + wave + ripple)
            let outline: Double
            if s < shoulder {
                outline = sqrt(max(0, 1 - pow((shoulder - s) / shoulder, 2)))
            } else {
                outline = pow(max(0, cos((s - shoulder) / (1 - shoulder) * .pi / 2)), 1.22)
            }
            let width = radius * outline * (1 + 0.02 * sin(t * 2.6 + s * 7 + tongue.phase))
            left.append(CGPoint(x: tongue.x + shift - width, y: y))
            right.append(CGPoint(x: tongue.x + shift + width, y: y))
        }
        let points = left + right.reversed()
        var path = Path()
        path.move(to: points[0])
        for index in 1..<(points.count - 1) {
            path.addQuadCurve(to: Self.middle(points[index], points[index + 1]), control: points[index])
        }
        path.closeSubpath()
        return path
    }

    private func flamePaths(_ tongues: [Tongue], _ t: Double, _ k: Double, _ e: Double) -> [Path] {
        tongues.map { tonguePath($0, t, k, e) }
    }

    private func drawFlame(_ context: GraphicsContext, _ c: Tones) {
        let e = feeling.energy + feeling.lift * 0.45
        // Each tongue is filled on its own: where they overlap, the colour stays the same.
        for path in flamePaths(Self.tongues, time, 1, e) {
            context.fill(path, with: Self.shade(c.deep, c.main, c.deep, -1.5, 0.7))
        }
        var inner = context
        inner.translateBy(x: 0, y: 0.07)
        for path in flamePaths(Self.tongues, time - 0.18, 0.80, e) {
            inner.fill(path, with: Self.shade(c.main, c.light, c.main, -1.2, 0.6))
        }
        inner.translateBy(x: 0, y: 0.07)
        inner.fill(tonguePath(Self.tongues[2], time - 0.34, 0.60, e), with: Self.shade(c.light, c.pale, c.light, -0.9, 0.5))
    }

    private func drawDrop(_ context: GraphicsContext, _ c: Tones) {
        let tongue = Tongue(x: 0, y: 0, radius: 0.70, height: 1.62 + feeling.lift * 0.14, curl: 0.10, phase: 0)
        let outline = tonguePath(tongue, time * 0.8, 1, feeling.energy * 0.6)
        context.fill(outline, with: Self.shade(c.light, c.main, c.deep, -1, 0.7))
        var inner = context
        inner.clip(to: outline)
        for (y, colour, opacity) in [(-0.16, c.light, 0.55), (0.30, c.pale, 0.60)] {
            var water = Path()
            water.move(to: CGPoint(x: -1, y: 1))
            for index in 0...20 {
                let x = -1 + Double(index) * 0.1
                let wave = 0.045 * sin(x * 5 + time * (1.6 + feeling.energy * 4)) + 0.02 * sin(x * 9 - time * 2)
                water.addLine(to: CGPoint(x: x, y: y + wave))
            }
            water.addLine(to: CGPoint(x: 1, y: 1))
            water.closeSubpath()
            inner.fill(water, with: .color(colour.opacity(opacity)))
        }
        let white = Color.white.opacity(0.8)
        inner.stroke(
            Self.arc(0.02, 0.02, 0.56, 1.02 * .pi, 1.27 * .pi), with: .color(white),
            style: StrokeStyle(lineWidth: 0.07, lineCap: .round))
        inner.fill(Self.circle(-0.27, -0.60, 0.035), with: .color(white))
        inner.stroke(
            Self.arc(0, 0, 0.63, 0.05 * .pi, 0.3 * .pi), with: .color(c.pale.opacity(0.45)),
            style: StrokeStyle(lineWidth: 0.05, lineCap: .round))
    }

    // MARK: Sprout

    private func leaf(
        _ context: GraphicsContext, _ x: Double, _ y: Double, _ angle: Double, _ l: Double, _ w: Double,
        _ from: Color, _ to: Color, _ vein: Color, side: Double = 1
    ) {
        var inner = context
        inner.translateBy(x: x, y: y)
        inner.rotate(by: .radians(angle))
        inner.scaleBy(x: 1, y: side)
        var outline = Path()
        outline.move(to: .zero)
        outline.addCurve(
            to: CGPoint(x: l, y: -w * 0.10), control1: CGPoint(x: l * 0.18, y: -w * 1.05),
            control2: CGPoint(x: l * 0.68, y: -w * 1.1))
        outline.addCurve(
            to: .zero, control1: CGPoint(x: l * 0.76, y: w * 0.72), control2: CGPoint(x: l * 0.24, y: w * 0.85))
        inner.fill(outline, with: .linearGradient(
            Gradient(colors: [from, to]), startPoint: .zero, endPoint: CGPoint(x: l, y: 0)))
        inner.clip(to: outline)
        var shade = Path()
        shade.move(to: .zero)
        shade.addQuadCurve(to: CGPoint(x: l, y: -w * 0.10), control: CGPoint(x: l * 0.5, y: -w * 0.10))
        shade.addLine(to: CGPoint(x: l, y: w * 2))
        shade.addLine(to: CGPoint(x: 0, y: w * 2))
        shade.closeSubpath()
        inner.fill(shade, with: .color(vein.opacity(0.30)))
        guard !isMini else { return }
        var veins = Path()
        veins.move(to: .zero)
        veins.addQuadCurve(to: CGPoint(x: l * 0.94, y: -w * 0.10), control: CGPoint(x: l * 0.5, y: -w * 0.10))
        for k in [0.3, 0.5, 0.7] {
            veins.move(to: CGPoint(x: l * k, y: -w * 0.07))
            veins.addLine(to: CGPoint(x: l * (k + 0.13), y: -w * 0.5))
            veins.move(to: CGPoint(x: l * k, y: -w * 0.07))
            veins.addLine(to: CGPoint(x: l * (k + 0.13), y: w * 0.34))
        }
        inner.stroke(veins, with: .color(vein.opacity(0.5)), style: StrokeStyle(lineWidth: 0.014, lineCap: .round))
    }

    private func drawSprout(_ context: GraphicsContext, _ c: Tones) {
        let sway = 0.08 * sin(time * 1.3) + 0.035 * sin(time * 2.9) * (1 + feeling.energy * 3)
        let lift = feeling.lift
        let breath = 0.012 * sin(time * 2)
        for (side, l, w, a) in [
            (-1.0, 0.98, 0.30, 0.62), (1, 0.98, 0.30, 0.62), (-1, 0.80, 0.26, 0.18), (1, 0.80, 0.26, 0.18)
        ] {
            let angle = -Double.pi / 2 + side * (a + 0.42 - lift * 0.04 + breath * 2 + sway * 0.25 * side)
            leaf(context, side * 0.10, 0.66, angle, l, w, c.deep, c.main, c.deep, side: side)
        }
        let top = CGPoint(x: sway * 1.1, y: -1.00 - lift * 0.05)
        var stem = Path()
        stem.move(to: CGPoint(x: 0.02, y: -0.42))
        stem.addCurve(to: top, control1: CGPoint(x: -0.05, y: -0.65), control2: CGPoint(x: 0.05 + sway * 0.4, y: -0.8))
        context.stroke(stem, with: .color(c.deep), style: StrokeStyle(lineWidth: 0.07, lineCap: .round))
        let droop = -lift * 0.5
        leaf(context, top.x * 0.55, -0.76, .pi + 0.42 - droop + sway, 0.50, 0.20, c.deep, c.main, c.deep, side: -1)
        leaf(context, top.x * 0.62, -0.80, -0.46 + droop + sway, 0.58, 0.22, c.deep, c.light, c.deep)

        let bulb = Self.smooth((0..<30).map { index in
            let a = Double(index) / 30 * 2 * .pi
            let y = sin(a)
            return CGPoint(x: cos(a) * (0.575 + 0.045 * y) * (1 + breath), y: 0.10 + y * 0.565 * (1 - breath))
        })
        context.fill(bulb, with: Self.shade(c.pale, c.pale, c.light, -0.5, 0.75))
        var inner = context
        inner.clip(to: bulb)
        var rim = Self.circle(0, 0.1, 1.1)
        rim.addPath(Self.ellipse(-0.10, 0.02, 0.60, 0.60, 0))
        inner.fill(rim, with: .color(c.light.opacity(0.42)), style: FillStyle(eoFill: true))
        inner.fill(Self.ellipse(-0.27, -0.27, 0.13, 0.07, -0.6), with: .color(.white.opacity(0.55)))

        for (index, item) in [
            (-1.0, 0.52, 0.20, 1.02), (1, 0.52, 0.20, 1.02), (-1, 0.40, 0.17, 0.50), (1, 0.40, 0.17, 0.50),
            (1, 0.30, 0.16, 0)
        ].enumerated() {
            let (side, l, w, a) = item
            leaf(
                context, index < 4 ? side * 0.05 : 0, 0.70, -Double.pi / 2 + side * (a + breath * 3), l, w, c.deep,
                index < 2 ? c.main : c.light, c.deep, side: side)
        }
        drawFlower(context, at: CGPoint(x: top.x, y: top.y - 0.03), turn: sway * 1.5, open: min(1, max(0, lift * 1.1)), c)
    }

    private func drawFlower(_ context: GraphicsContext, at point: CGPoint, turn: Double, open: Double, _ c: Tones) {
        var flower = context
        flower.translateBy(x: point.x, y: point.y)
        flower.rotate(by: .radians(turn))
        let radius = 0.075 + 0.075 * open
        guard open > 0.08 else {
            flower.fill(Self.ellipse(0, 0, 0.062, 0.085, 0), with: .color(c.light))
            return
        }
        for index in 0..<5 {
            var petal = flower
            petal.rotate(by: .radians(Double(index) * 1.2566 + 0.3))
            let shape = Self.ellipse(0, -radius * 0.95, radius * 0.62, radius * 0.92, 0)
            petal.fill(shape, with: .color(Color(hex: index % 2 == 1 ? 0xFFFDF6 : 0xFDF3E4)))
            petal.stroke(shape, with: .color(c.main.opacity(0.5)), lineWidth: 0.012)
        }
        flower.fill(Self.circle(0, 0, radius * 0.48), with: .color(Color(hex: 0xE9B552)))
    }

    // MARK: Cloud and moon

    private func drawCloud(_ context: GraphicsContext, _ c: Tones) {
        let breath = 1 + 0.02 * sin(time * 1.5) + feeling.lift * 0.03
        let puffs = [
            (-0.56, 0.22, 0.36), (0.58, 0.24, 0.34), (-0.34, -0.16, 0.42), (0.30, -0.24, 0.48), (0, 0.18, 0.54),
            (-0.02, -0.34, 0.36)
        ]
        func cloud(_ dy: Double, _ scale: Double) -> Path {
            var path = Path()
            for (index, puff) in puffs.enumerated() {
                let wobble = 1 + 0.03 * sin(time * (1.7 + feeling.energy * 3) + Double(index) * 1.9)
                path.addPath(Self.circle(puff.0, puff.1 + dy, puff.2 * breath * scale * wobble))
            }
            return path
        }
        var outline = cloud(0, 1)
        outline.addRect(CGRect(x: -0.56, y: 0.2, width: 1.14, height: 0.38))
        context.fill(outline, with: Self.shade(c.light, c.light, c.main, -0.8, 0.6))
        var inner = context
        inner.clip(to: outline)
        inner.fill(cloud(-0.13, 0.90), with: .color(c.pale.opacity(0.9)))
        inner.fill(Self.blob(0.1, 0.72, 1.1, 0.26, time, 0.05), with: .color(c.main.opacity(0.55)))
        guard !isMini else { return }
        let drops = feeling.lift < -0.5 ? 5 : feeling.energy > 0.5 ? 4 : 0
        for index in 0..<drops {
            let q = (time * 0.7 + Double(index) * 0.37).truncatingRemainder(dividingBy: 1)
            context.fill(
                Self.ellipse(-0.44 + Double(index) * 0.22, 0.68 + q * 0.30, 0.024, 0.05, 0),
                with: .color(c.main.opacity((1 - q) * 0.8)))
        }
    }

    private func drawMoon(_ context: GraphicsContext, _ c: Tones) {
        let outline = Self.blob(0, -0.06, 0.74, 0.74, time, 0.004)
        context.fill(outline, with: Self.shade(c.pale, c.light, c.main, -0.8, 0.75))
        var inner = context
        inner.clip(to: outline)
        for (x, y, r) in [
            (0.40, -0.42, 0.13), (-0.46, -0.40, 0.09), (0.52, 0.22, 0.10), (-0.30, 0.52, 0.12), (0.16, -0.62, 0.06)
        ] {
            inner.fill(Self.ellipse(x, y, r, r * 0.86, 0.3), with: .color(c.main.opacity(0.42)))
        }
        let shift = 0.06 * sin(time * 0.4)
        var night = Self.circle(0, -0.06, 1.2)
        night.addPath(Self.circle(-0.24 - shift, -0.22, 0.83))
        inner.fill(night, with: .color(c.deep.opacity(0.5)), style: FillStyle(eoFill: true))
        guard !isMini else { return }
        let count = 5
        for index in 0..<count {
            let i = Double(index)
            let speed = 0.35 + feeling.energy * 1.6 + max(0, feeling.lift) * 0.35
            let angle = time * speed + i * 2 * .pi / Double(count)
            let x = cos(angle) * 1.08
            let y = -0.06 + sin(angle) * 0.30 - cos(angle) * 0.26
            guard abs(x) >= 0.74 else { continue }
            let radius = (index % 2 == 1 ? 0.045 : 0.07) * (1 + 0.25 * sin(time * 3 + i * 2))
            var star = Path()
            for corner in 0..<8 {
                let b = Double(corner) * .pi / 4
                let r = corner % 2 == 1 ? radius * 0.36 : radius
                let point = CGPoint(x: x + cos(b) * r, y: y + sin(b) * r)
                if corner == 0 { star.move(to: point) } else { star.addLine(to: point) }
            }
            star.closeSubpath()
            context.fill(star, with: .color(index % 2 == 1 ? c.main : c.deep))
        }
    }

    // MARK: Pebbles

    private func stone(
        _ context: GraphicsContext, _ x: Double, _ y: Double, _ a: Double, _ b: Double, _ seed: Double,
        _ colour: Color, _ shadow: Color, _ light: Color
    ) {
        let outline = Self.stonePath(x, y, a, b, seed)
        context.fill(outline, with: .color(colour))
        var inner = context
        inner.clip(to: outline)
        for (dx, dy, wide, high, opacity) in [(0.13, 0.24, 1.0, 1.0, 0.60), (0.05, 0.55, 1.12, 1.22, 0.45)] {
            var shade = Path(CGRect(x: x - 2, y: y - 2, width: 4, height: 4))
            shade.addPath(Self.stonePath(x - a * dx, y - b * dy, a * wide, b * high, seed))
            inner.fill(shade, with: .color(shadow.opacity(opacity)), style: FillStyle(eoFill: true))
        }
        inner.fill(Self.ellipse(x - a * 0.34, y - b * 0.60, a * 0.36, b * 0.17, -0.14), with: .color(light.opacity(0.75)))
    }

    private func moss(_ context: GraphicsContext, _ dots: [(Double, Double, Double)], _ hex: UInt32, _ flat: Double) {
        var path = Path()
        for dot in dots { path.addPath(Self.ellipse(dot.0, dot.1, dot.2, dot.2 * flat, 0)) }
        context.fill(path, with: .color(Color(hex: hex)))
    }

    private func drawPebbles(_ context: GraphicsContext, _ c: Tones) {
        let wobble = 0.022 * sin(time * 1.1) * (1 + feeling.energy * 3.5)
        let lift = feeling.lift
        let shadow = c.deep.opacity(0.45)
        stone(context, 0.02, 0.60, 0.84, 0.15, 1.2, c.main, c.deep, c.light)
        context.fill(Self.ellipse(0, 0.50, 0.60, 0.045, 0), with: .color(shadow))
        stone(context, wobble * 0.5, 0.12, 0.735, 0.455, 4.1, c.light, c.main, c.pale)

        var face = context
        face.clip(to: Self.stonePath(wobble * 0.5, 0.12, 0.735, 0.455, 4.1))
        var line = Path()
        line.move(to: CGPoint(x: 0.50, y: -0.40))
        line.addCurve(
            to: CGPoint(x: 0.66, y: 0.44),
            control1: CGPoint(x: 0.56, y: -0.15), control2: CGPoint(x: 0.50, y: 0.10))
        face.stroke(
            line, with: .color(Color(hex: 0xFFFDF8).opacity(0.7)),
            style: StrokeStyle(lineWidth: 0.030, lineCap: .round))
        moss(
            face,
            [(-0.66, -0.12, 0.13), (-0.52, -0.21, 0.14), (-0.36, -0.29, 0.12), (-0.70, 0.04, 0.09), (-0.22, -0.33, 0.08)],
            0x6F8F68, 0.8)
        moss(face, [(-0.64, -0.17, 0.10), (-0.50, -0.26, 0.11), (-0.35, -0.33, 0.09)], 0x93B083, 0.7)

        let hop = max(0, lift) * 0.12 * abs(sin(time * 4))
        let turn = wobble * 1.8 + (lift < -0.3 ? 0.12 : 0)
        if hop < 0.03 { context.fill(Self.ellipse(0.03 + wobble, -0.325, 0.27, 0.045, 0), with: .color(shadow)) }
        var top = context
        top.translateBy(x: 0.03 + wobble * 1.4, y: -0.475 - hop + (lift < -0.3 ? 0.02 : 0))
        top.rotate(by: .radians(turn))
        stone(top, 0, 0, 0.40, 0.175, 2.6, c.main, c.deep, c.light)
        top.translateBy(x: 0.02, y: -0.265 - max(0, lift) * 0.08 * abs(sin(time * 4 + 0.5)))
        top.rotate(by: .radians(-turn * 0.6))
        stone(top, 0, 0, 0.235, 0.115, 0.4, c.light, c.main, c.pale)
        let bend = 0.10 * sin(time * 1.7) * (1 + feeling.energy * 2)
        let tip = CGPoint(x: 0.03 + bend * 0.3, y: -0.235)
        var stem = Path()
        stem.move(to: CGPoint(x: 0.02, y: -0.09))
        stem.addQuadCurve(to: tip, control: CGPoint(x: 0.01, y: -0.18))
        top.stroke(stem, with: .color(Color(hex: 0x6F8F68)), style: StrokeStyle(lineWidth: 0.028, lineCap: .round))
        let green = Color(hex: 0x5B7A55)
        leaf(top, tip.x, -0.225, -0.55 - lift * 0.35 + bend, 0.20, 0.075, Color(hex: 0x7F9F72), Color(hex: 0xA9C394), green)
        leaf(
            top, tip.x, -0.225, .pi + 0.55 + lift * 0.35 + bend, 0.15, 0.06,
            Color(hex: 0x6F8F68), Color(hex: 0x93B083), green, side: -1)
        moss(context, [(0.56, 0.53, 0.09), (0.68, 0.55, 0.07), (0.45, 0.55, 0.06)], 0x6F8F68, 0.55)
    }

    // MARK: Face

    private func drawFace(_ context: GraphicsContext) {
        var face = context
        let shown = min(1, (pose.growth - 0.55) / 0.35)
        face.opacity = shown
        let ink = Color(hex: 0x33262A)
        let lx = pose.look.x * 0.10
        let by = build.face + pose.look.y * 0.07
        let apart = look.nature == .cloud || look.nature == .moon ? 0.27 : 0.235
        if !isMini, feeling.cheeks > 0.05 {
            for side in [-1.0, 1.0] {
                face.fill(
                    Self.ellipse(side * (apart + 0.13) + lx * 0.9, by + 0.13, 0.085, 0.052, 0),
                    with: .color(Color(hex: 0xE2705C).opacity(min(1, feeling.cheeks) * 0.34)))
            }
        }
        for side in [-1.0, 1.0] { drawEye(face, side, side * apart + lx, by, lx, ink) }
        if !isMini { drawMouth(face, lx * 1.15, by + 0.165, ink) }
    }

    private func drawEye(_ face: GraphicsContext, _ side: Double, _ x: Double, _ y: Double, _ lx: Double, _ ink: Color) {
        let open = max(0.05, feeling.eyeOpen * (1 - pose.blink))
        let peaceful = look.eyes == .peaceful && !isMini && pose.isCalm && feeling.eyeOpen > 0.9 && feeling.eyeOpen < 1.05
        if feeling.eyesClosed > 0.5 || peaceful || open < 0.16 {
            let smiles = feeling.eyesClosed > 0.5 && !peaceful
            let arc = smiles
                ? Self.arc(x, y + 0.045, 0.085, 1.16 * .pi, 1.84 * .pi)
                : Self.arc(x, y - 0.04, 0.085, 0.16 * .pi, 0.84 * .pi)
            face.stroke(arc, with: .color(ink), style: StrokeStyle(lineWidth: isMini ? 0.085 : 0.05, lineCap: .round))
        } else {
            let attentive = look.eyes == .attentive
            let grown = 0.82 + 0.18 * feeling.eyeOpen
            let rx = (isMini ? 0.085 : attentive ? 0.060 : 0.064) * grown
            let ry = (isMini ? 0.12 : attentive ? 0.122 : 0.074) * open
            var eye = face
            if feeling.lids > 0.05 {
                eye.clip(to: Path(CGRect(x: x - 0.2, y: y - ry + ry * 2 * feeling.lids * 0.55, width: 0.4, height: 0.5)))
            }
            eye.fill(Self.ellipse(x, y, rx, ry, 0), with: .color(ink))
            if !isMini, open > 0.5 {
                eye.fill(
                    Self.circle(x + rx * 0.32 + lx * 0.12, y - ry * 0.38, rx * (feeling.eyeOpen > 1.2 ? 0.38 : 0.28)),
                    with: .color(Color(hex: 0xFFFAF2)))
            }
        }
        guard !isMini, feeling.brows > 0.05 else { return }
        let up = y - 0.155 - 0.045 * feeling.brows - (feeling.energy > 0.5 && side > 0 ? 0.05 : 0)
        let slope = -feeling.browAngle * 0.06 * side
        var brow = Path()
        brow.move(to: CGPoint(x: x - 0.07, y: up - slope))
        brow.addQuadCurve(to: CGPoint(x: x + 0.07, y: up + slope), control: CGPoint(x: x, y: up - 0.028))
        face.stroke(
            brow, with: .color(ink.opacity(min(1, feeling.brows))), style: StrokeStyle(lineWidth: 0.036, lineCap: .round))
    }

    private func drawMouth(_ face: GraphicsContext, _ x: Double, _ y: Double, _ ink: Color) {
        let wide = 0.072 * feeling.mouthWidth
        let open = feeling.mouthOpen
        let smile = feeling.smile
        var mouth = Path()
        guard open > 0.09 else {
            mouth.move(to: CGPoint(x: x - wide, y: y - 0.022 * smile))
            mouth.addQuadCurve(to: CGPoint(x: x + wide, y: y - 0.022 * smile), control: CGPoint(x: x, y: y + 0.05 * smile))
            face.stroke(mouth, with: .color(ink), style: StrokeStyle(lineWidth: 0.036, lineCap: .round))
            return
        }
        let corner = y - 0.012 * smile
        mouth.move(to: CGPoint(x: x - wide, y: corner))
        mouth.addQuadCurve(
            to: CGPoint(x: x + wide, y: corner), control: CGPoint(x: x, y: y + 0.02 - 0.05 * (1 - min(1, smile))))
        mouth.addCurve(
            to: CGPoint(x: x - wide, y: corner), control1: CGPoint(x: x + wide * 1.05, y: y + 0.15 * open),
            control2: CGPoint(x: x - wide * 1.05, y: y + 0.15 * open))
        face.fill(mouth, with: .color(ink))
        var inside = face
        inside.clip(to: mouth)
        inside.fill(Self.ellipse(x, y + 0.115 * open + 0.02, wide * 0.7, 0.05, 0), with: .color(Color(hex: 0xD9776A)))
    }

    // MARK: Shapes

    private static func middle(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }

    /// A closed soft line through the middles of the points.
    private static func smooth(_ points: [CGPoint]) -> Path {
        var path = Path()
        let count = points.count
        path.move(to: middle(points[count - 1], points[0]))
        for index in 0..<count {
            path.addQuadCurve(to: middle(points[index], points[(index + 1) % count]), control: points[index])
        }
        path.closeSubpath()
        return path
    }

    private static func blob(_ x: Double, _ y: Double, _ a: Double, _ b: Double, _ t: Double, _ w: Double) -> Path {
        smooth((0..<28).map { index in
            let o = Double(index) / 28 * 2 * .pi
            let r = 1 + w * sin(o * 3 + t * 1.6) + w * 0.6 * sin(o * 2 - t * 1.1)
            return CGPoint(x: x + cos(o) * a * r, y: y + sin(o) * b * r)
        })
    }

    private static func stonePath(_ x: Double, _ y: Double, _ a: Double, _ b: Double, _ seed: Double) -> Path {
        smooth((0..<30).map { index in
            let o = Double(index) / 30 * 2 * .pi
            let r = 1 + 0.035 * sin(o * 2 + seed) + 0.025 * sin(o * 3 + seed * 2.3)
            return CGPoint(x: x + rounded(cos(o)) * a * r, y: y + rounded(sin(o)) * b * r)
        })
    }

    /// Between a circle and a square.
    private static func rounded(_ value: Double) -> Double {
        (value < 0 ? -1 : 1) * pow(abs(value), 2 / 2.3)
    }

    private static func circle(_ x: Double, _ y: Double, _ r: Double) -> Path {
        Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
    }

    private static func ellipse(_ x: Double, _ y: Double, _ rx: Double, _ ry: Double, _ angle: Double) -> Path {
        let path = Path(ellipseIn: CGRect(x: -rx, y: -ry, width: rx * 2, height: ry * 2))
        return path.applying(CGAffineTransform(rotationAngle: angle).concatenating(CGAffineTransform(translationX: x, y: y)))
    }

    private static func arc(_ x: Double, _ y: Double, _ r: Double, _ from: Double, _ to: Double) -> Path {
        var path = Path()
        path.addArc(
            center: CGPoint(x: x, y: y), radius: r, startAngle: .radians(from), endAngle: .radians(to), clockwise: false)
        return path
    }

    private static func shade(
        _ a: Color, _ b: Color, _ c: Color, _ top: Double, _ bottom: Double
    ) -> GraphicsContext.Shading {
        .linearGradient(
            Gradient(stops: [.init(color: a, location: 0), .init(color: b, location: 0.6), .init(color: c, location: 1)]),
            startPoint: CGPoint(x: -0.15, y: top), endPoint: CGPoint(x: 0.15, y: bottom))
    }
}
