import SwiftUI
import ProgressCore

// The three growing elements, drawn in code (Canvas), in eight stages each. Everything is original: simple rounded
// shapes, soft colours from the design system, no image. Positions are fractions of a square drawing area.
// The drawing is decorative: the scene around it carries the text alternative for VoiceOver.

/// A square drawing of one element at one stage.
struct GrowthPlantView: View {
    let element: GrowingElement
    let stage: GrowthStage
    var cosmetics: [GrowthCosmetic] = []

    var body: some View {
        Canvas { context, size in
            let painter = Painter(context: context, size: size)
            GrowthDrawing.draw(painter, element: element, stage: stage, cosmetics: cosmetics)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

// MARK: - Painter

struct Painter {
    let context: GraphicsContext
    let size: CGSize
    /// Height of the soil, as a fraction of the drawing.
    let ground: CGFloat = 0.84

    func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * size.width, y: y * size.height) }
    /// A length given as a fraction of the drawing.
    func len(_ value: CGFloat) -> CGFloat { value * min(size.width, size.height) }

    func fill(_ path: Path, _ color: Color) { context.fill(path, with: .color(color)) }

    func stroke(_ path: Path, _ color: Color, width: CGFloat) {
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }

    func circle(_ center: CGPoint, r: CGFloat, _ color: Color) {
        fill(Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)), color)
    }

    func ellipse(_ center: CGPoint, rx: CGFloat, ry: CGFloat, _ color: Color) {
        fill(Path(ellipseIn: CGRect(x: center.x - rx, y: center.y - ry, width: rx * 2, height: ry * 2)), color)
    }

    /// A leaf growing from `base`, `degrees` away from the vertical (positive = to the right).
    func leaf(base: CGPoint, length: CGFloat, width: CGFloat, degrees: Double, _ color: Color) {
        let rect = CGRect(x: -width / 2, y: -length, width: width, height: length)
        let transform = CGAffineTransform(translationX: base.x, y: base.y).rotated(by: CGFloat(degrees * .pi / 180))
        fill(LeafShape().path(in: rect).applying(transform), color)
    }

    /// Control point of the stem, bent a little sideways.
    func control(from a: CGPoint, to b: CGPoint, bend: CGFloat) -> CGPoint {
        CGPoint(x: (a.x + b.x) / 2 + bend * size.width, y: (a.y + b.y) / 2)
    }

    func stem(from a: CGPoint, to b: CGPoint, width: CGFloat, bend: CGFloat = 0, _ color: Color = DSColor.stem) {
        var path = Path()
        path.move(to: a)
        path.addQuadCurve(to: b, control: control(from: a, to: b, bend: bend))
        stroke(path, color, width: width)
    }

    /// The point at `t` (0...1) along a stem.
    func point(from a: CGPoint, to b: CGPoint, bend: CGFloat, t: CGFloat) -> CGPoint {
        let c = control(from: a, to: b, bend: bend)
        let u = 1 - t
        return CGPoint(
            x: u * u * a.x + 2 * u * t * c.x + t * t * b.x,
            y: u * u * a.y + 2 * u * t * c.y + t * t * b.y)
    }

    func flower(_ center: CGPoint, r: CGFloat, petal: Color) {
        for index in 0..<5 {
            let angle = Double(index) * 2 * .pi / 5 - .pi / 2
            let c = CGPoint(x: center.x + CGFloat(cos(angle)) * r * 0.62, y: center.y + CGFloat(sin(angle)) * r * 0.62)
            circle(c, r: r * 0.5, petal)
        }
        circle(center, r: r * 0.42, DSColor.blossomYellow == petal ? DSColor.fruit : DSColor.blossomYellow)
    }

    func bud(_ center: CGPoint, r: CGFloat) {
        leaf(base: CGPoint(x: center.x, y: center.y + r * 0.9), length: r * 1.6, width: r * 1.2, degrees: -35, DSColor.leaf)
        leaf(base: CGPoint(x: center.x, y: center.y + r * 0.9), length: r * 1.6, width: r * 1.2, degrees: 35, DSColor.leafDark)
        circle(center, r: r, DSColor.blossomPink)
    }

    func sparkle(_ center: CGPoint, r: CGFloat, _ color: Color) {
        fill(SparkleShape().path(in: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)), color)
    }

    func butterfly(_ center: CGPoint, r: CGFloat) {
        circle(CGPoint(x: center.x - r * 0.6, y: center.y - r * 0.35), r: r * 0.65, DSColor.blossomLilac)
        circle(CGPoint(x: center.x + r * 0.6, y: center.y - r * 0.35), r: r * 0.65, DSColor.blossomLilac)
        circle(CGPoint(x: center.x - r * 0.45, y: center.y + r * 0.35), r: r * 0.45, DSColor.blossomPink)
        circle(CGPoint(x: center.x + r * 0.45, y: center.y + r * 0.35), r: r * 0.45, DSColor.blossomPink)
        fill(
            Path(roundedRect: CGRect(x: center.x - r * 0.1, y: center.y - r * 0.6, width: r * 0.2, height: r * 1.3), cornerRadius: r * 0.1),
            DSColor.avatarInk)
    }
}

// MARK: - Drawing

private enum Tip {
    case none
    case bud
    case flower(Color)
}

private struct StemSpec {
    var x: CGFloat
    var height: CGFloat
    var pairs: Int
    var leaf: CGFloat
    var tip: Tip = .none
    var bloom: CGFloat = 0.055
    var bend: CGFloat = 0
}

enum GrowthDrawing {
    static func draw(_ g: Painter, element: GrowingElement, stage: GrowthStage, cosmetics: [GrowthCosmetic]) {
        mound(g)
        switch element {
        case .sprout: drawSprout(g, stage)
        case .tree: drawTree(g, stage)
        case .garden: drawGarden(g, stage)
        }
        drawCosmetics(g, element: element, cosmetics: cosmetics)
    }

    // MARK: Common

    private static func mound(_ g: Painter) {
        g.ellipse(g.p(0.5, g.ground + 0.02), rx: g.len(0.3), ry: g.len(0.06), DSColor.soil)
    }

    private static func seed(_ g: Painter) {
        g.ellipse(g.p(0.5, g.ground - 0.005), rx: g.len(0.04), ry: g.len(0.026), DSColor.seed)
        g.ellipse(g.p(0.49, g.ground - 0.012), rx: g.len(0.015), ry: g.len(0.008), Color.white.opacity(0.45))
    }

    private static func grass(_ g: Painter, x: CGFloat, scale: CGFloat = 1) {
        let base = g.p(x, g.ground + 0.005)
        let blades: [(degrees: Double, factor: CGFloat)] = [(-28, 0.8), (0, 1.0), (26, 0.75)]
        for (degrees, factor) in blades {
            g.leaf(base: base, length: g.len(0.07 * scale * factor), width: g.len(0.03), degrees: degrees, DSColor.leaf)
        }
    }

    private static func drawStem(_ g: Painter, _ spec: StemSpec) {
        let base = g.p(spec.x, g.ground)
        let top = g.p(spec.x, g.ground - spec.height)
        g.stem(from: base, to: top, width: g.len(0.022), bend: spec.bend)
        for index in 0..<spec.pairs {
            let t = 0.3 + 0.5 * CGFloat(index) / CGFloat(max(1, spec.pairs))
            let point = g.point(from: base, to: top, bend: spec.bend, t: t)
            let length = g.len(spec.leaf * (1 - 0.12 * CGFloat(index)))
            g.leaf(base: point, length: length, width: length * 0.5, degrees: -58, DSColor.leaf)
            g.leaf(base: point, length: length, width: length * 0.5, degrees: 58, DSColor.leafDark)
        }
        // Two small leaves at the top while there is no bloom there.
        switch spec.tip {
        case .none:
            g.leaf(base: top, length: g.len(spec.leaf * 0.9), width: g.len(spec.leaf * 0.45), degrees: -22, DSColor.leaf)
            g.leaf(base: top, length: g.len(spec.leaf * 0.9), width: g.len(spec.leaf * 0.45), degrees: 22, DSColor.leafDark)
        case .bud:
            g.bud(CGPoint(x: top.x, y: top.y - g.len(0.02)), r: g.len(0.032))
        case .flower(let color):
            g.flower(CGPoint(x: top.x, y: top.y - g.len(spec.bloom * 0.5)), r: g.len(spec.bloom), petal: color)
        }
    }

    // MARK: Sprout (a small plant)

    private static func drawSprout(_ g: Painter, _ stage: GrowthStage) {
        let pink = DSColor.blossomPink, yellow = DSColor.blossomYellow, lilac = DSColor.blossomLilac
        let specs: [StemSpec]
        switch stage {
        case .seed:
            seed(g)
            return
        case .sprout:
            specs = [StemSpec(x: 0.5, height: 0.1, pairs: 1, leaf: 0.07)]
        case .shoot:
            specs = [StemSpec(x: 0.5, height: 0.22, pairs: 2, leaf: 0.1)]
        case .youngPlant:
            specs = [StemSpec(x: 0.5, height: 0.34, pairs: 3, leaf: 0.12)]
        case .buds:
            specs = [
                StemSpec(x: 0.5, height: 0.42, pairs: 3, leaf: 0.13, tip: .bud),
                StemSpec(x: 0.4, height: 0.22, pairs: 1, leaf: 0.09, tip: .bud, bend: -0.03),
                StemSpec(x: 0.6, height: 0.24, pairs: 1, leaf: 0.09, tip: .bud, bend: 0.03)
            ]
        case .flowers:
            specs = [
                StemSpec(x: 0.5, height: 0.46, pairs: 3, leaf: 0.13, tip: .flower(pink), bloom: 0.06),
                StemSpec(x: 0.38, height: 0.28, pairs: 2, leaf: 0.1, tip: .flower(yellow), bend: -0.03),
                StemSpec(x: 0.62, height: 0.3, pairs: 2, leaf: 0.1, tip: .flower(lilac), bend: 0.03)
            ]
        case .shrub:
            specs = [
                StemSpec(x: 0.5, height: 0.5, pairs: 3, leaf: 0.13, tip: .flower(pink), bloom: 0.065),
                StemSpec(x: 0.36, height: 0.38, pairs: 3, leaf: 0.11, tip: .flower(yellow), bend: -0.04),
                StemSpec(x: 0.64, height: 0.4, pairs: 3, leaf: 0.11, tip: .flower(lilac), bend: 0.04),
                StemSpec(x: 0.26, height: 0.26, pairs: 2, leaf: 0.09, tip: .flower(pink), bend: -0.03),
                StemSpec(x: 0.74, height: 0.28, pairs: 2, leaf: 0.09, tip: .flower(yellow), bend: 0.03)
            ]
        case .fullBloom:
            specs = [
                StemSpec(x: 0.5, height: 0.54, pairs: 3, leaf: 0.14, tip: .flower(pink), bloom: 0.075),
                StemSpec(x: 0.36, height: 0.42, pairs: 3, leaf: 0.12, tip: .flower(yellow), bloom: 0.068, bend: -0.04),
                StemSpec(x: 0.64, height: 0.44, pairs: 3, leaf: 0.12, tip: .flower(lilac), bloom: 0.068, bend: 0.04),
                StemSpec(x: 0.25, height: 0.3, pairs: 2, leaf: 0.1, tip: .flower(pink), bloom: 0.06, bend: -0.03),
                StemSpec(x: 0.75, height: 0.32, pairs: 2, leaf: 0.1, tip: .flower(yellow), bloom: 0.06, bend: 0.03),
                StemSpec(x: 0.44, height: 0.3, pairs: 2, leaf: 0.09, tip: .flower(lilac), bloom: 0.055),
                StemSpec(x: 0.57, height: 0.28, pairs: 2, leaf: 0.09, tip: .flower(DSColor.blossomWhite), bloom: 0.055)
            ]
        }
        // Back to front: the tallest first.
        for spec in specs.sorted(by: { $0.height > $1.height }) { drawStem(g, spec) }
    }

    // MARK: Tree

    private static func drawTree(_ g: Painter, _ stage: GrowthStage) {
        switch stage {
        case .seed:
            seed(g)
        case .sprout:
            drawStem(g, StemSpec(x: 0.5, height: 0.1, pairs: 1, leaf: 0.07))
        case .shoot:
            drawStem(g, StemSpec(x: 0.5, height: 0.22, pairs: 2, leaf: 0.1))
        default:
            let index = stage.rawValue
            let trunkHeight: [CGFloat] = [0, 0, 0, 0.3, 0.34, 0.38, 0.42, 0.45]
            let trunkWidth: [CGFloat] = [0, 0, 0, 0.03, 0.035, 0.045, 0.055, 0.065]
            let crownRadius: [CGFloat] = [0, 0, 0, 0.13, 0.16, 0.19, 0.22, 0.25]
            let height = trunkHeight[index], radius = crownRadius[index]
            let base = g.p(0.5, g.ground)
            let top = g.p(0.5, g.ground - height)
            g.stem(from: base, to: top, width: g.len(trunkWidth[index]), DSColor.trunk)
            if index >= 5 {
                let mid = g.p(0.5, g.ground - height * 0.55)
                g.stem(from: mid, to: g.p(0.5 - radius * 0.7, g.ground - height * 0.85), width: g.len(0.02), DSColor.trunk)
                g.stem(from: mid, to: g.p(0.5 + radius * 0.7, g.ground - height * 0.85), width: g.len(0.02), DSColor.trunk)
            }
            let center = g.p(0.5, g.ground - height - radius * 0.45)
            let r = g.len(radius)
            g.circle(CGPoint(x: center.x - r * 0.7, y: center.y + r * 0.25), r: r * 0.7, DSColor.leafDark)
            g.circle(CGPoint(x: center.x + r * 0.7, y: center.y + r * 0.25), r: r * 0.7, DSColor.leafDark)
            g.circle(center, r: r, DSColor.leaf)
            g.circle(CGPoint(x: center.x - r * 0.1, y: center.y - r * 0.55), r: r * 0.62, DSColor.leaf)
            g.circle(CGPoint(x: center.x - r * 0.3, y: center.y - r * 0.3), r: r * 0.35, Color.white.opacity(0.12))
            let count = [0, 0, 0, 0, 4, 6, 9, 12][index]
            for blossom in 0..<count {
                let offset = Self.crownOffsets[blossom]
                let point = CGPoint(x: center.x + offset.x * r * 0.85, y: center.y + offset.y * r * 0.85)
                if index == 4 {
                    g.circle(point, r: g.len(0.016), DSColor.blossomPink)
                } else {
                    g.flower(point, r: g.len(index >= 6 ? 0.03 : 0.026), petal: Self.blossomColors[blossom % Self.blossomColors.count])
                }
            }
        }
    }

    /// Fixed places of the blossoms inside the crown (fractions of its radius): always the same.
    private static let crownOffsets: [CGPoint] = [
        CGPoint(x: -0.55, y: -0.1), CGPoint(x: 0.5, y: -0.2), CGPoint(x: 0.0, y: -0.6), CGPoint(x: -0.25, y: 0.35),
        CGPoint(x: 0.45, y: 0.3), CGPoint(x: -0.75, y: 0.3), CGPoint(x: 0.78, y: 0.1), CGPoint(x: 0.12, y: -0.15),
        CGPoint(x: -0.38, y: -0.5), CGPoint(x: 0.38, y: -0.62), CGPoint(x: 0.05, y: 0.55), CGPoint(x: -0.12, y: 0.1)
    ]

    private static let blossomColors: [Color] = [
        DSColor.blossomPink, DSColor.blossomWhite, DSColor.blossomPink, DSColor.blossomYellow
    ]

    // MARK: Garden corner

    private static func drawGarden(_ g: Painter, _ stage: GrowthStage) {
        let pink = DSColor.blossomPink, yellow = DSColor.blossomYellow, lilac = DSColor.blossomLilac
        let index = stage.rawValue
        if index >= 6 { fence(g) }
        if index >= 2 { grass(g, x: 0.3); grass(g, x: 0.7, scale: 0.9) }
        if index >= 3 { grass(g, x: 0.42, scale: 0.7) }
        if index >= 4 { stones(g, count: index >= 5 ? 2 : 1) }

        let specs: [StemSpec]
        switch stage {
        case .seed:
            seed(g)
            return
        case .sprout:
            specs = [StemSpec(x: 0.5, height: 0.1, pairs: 1, leaf: 0.07)]
        case .shoot:
            specs = [StemSpec(x: 0.5, height: 0.2, pairs: 2, leaf: 0.09)]
        case .youngPlant:
            specs = [
                StemSpec(x: 0.4, height: 0.22, pairs: 2, leaf: 0.09, bend: -0.02),
                StemSpec(x: 0.6, height: 0.28, pairs: 2, leaf: 0.1, bend: 0.02)
            ]
        case .buds:
            specs = [
                StemSpec(x: 0.32, height: 0.26, pairs: 2, leaf: 0.09, tip: .bud, bend: -0.02),
                StemSpec(x: 0.5, height: 0.34, pairs: 3, leaf: 0.1, tip: .bud),
                StemSpec(x: 0.68, height: 0.26, pairs: 2, leaf: 0.09, tip: .bud, bend: 0.02)
            ]
        case .flowers:
            specs = [
                StemSpec(x: 0.32, height: 0.26, pairs: 2, leaf: 0.09, tip: .flower(yellow), bend: -0.02),
                StemSpec(x: 0.5, height: 0.34, pairs: 3, leaf: 0.1, tip: .flower(pink)),
                StemSpec(x: 0.68, height: 0.26, pairs: 2, leaf: 0.09, tip: .flower(lilac), bend: 0.02)
            ]
        case .shrub:
            bush(g, x: 0.2, blossoms: false)
            specs = [
                StemSpec(x: 0.34, height: 0.26, pairs: 2, leaf: 0.09, tip: .flower(yellow), bend: -0.02),
                StemSpec(x: 0.5, height: 0.36, pairs: 3, leaf: 0.1, tip: .flower(pink)),
                StemSpec(x: 0.66, height: 0.26, pairs: 2, leaf: 0.09, tip: .flower(lilac), bend: 0.02),
                StemSpec(x: 0.78, height: 0.2, pairs: 1, leaf: 0.08, tip: .flower(pink), bend: 0.02)
            ]
        case .fullBloom:
            bush(g, x: 0.2, blossoms: true)
            specs = [
                StemSpec(x: 0.34, height: 0.28, pairs: 2, leaf: 0.09, tip: .flower(yellow), bloom: 0.06, bend: -0.02),
                StemSpec(x: 0.5, height: 0.4, pairs: 3, leaf: 0.11, tip: .flower(pink), bloom: 0.07),
                StemSpec(x: 0.66, height: 0.28, pairs: 2, leaf: 0.09, tip: .flower(lilac), bloom: 0.06, bend: 0.02),
                StemSpec(x: 0.78, height: 0.22, pairs: 1, leaf: 0.08, tip: .flower(pink), bend: 0.02),
                StemSpec(x: 0.42, height: 0.2, pairs: 1, leaf: 0.07, tip: .flower(DSColor.blossomWhite)),
                StemSpec(x: 0.58, height: 0.2, pairs: 1, leaf: 0.07, tip: .flower(yellow))
            ]
        }
        for spec in specs.sorted(by: { $0.height > $1.height }) { drawStem(g, spec) }
    }

    private static func fence(_ g: Painter) {
        let top = g.ground - 0.2
        for index in 0..<6 {
            let x = 0.56 + CGFloat(index) * 0.07
            let rect = CGRect(x: g.p(x, 0).x - g.len(0.02), y: g.p(0, top).y, width: g.len(0.04), height: g.len(0.2))
            g.fill(Path(roundedRect: rect, cornerRadius: g.len(0.018)), DSColor.trunk.opacity(0.85))
        }
        var rail = Path()
        rail.move(to: g.p(0.54, top + 0.06))
        rail.addLine(to: g.p(0.95, top + 0.06))
        g.stroke(rail, DSColor.trunk, width: g.len(0.016))
    }

    private static func stones(_ g: Painter, count: Int) {
        let stone = Color(light: 0xCFC6BC, dark: 0x7E7688)
        g.ellipse(g.p(0.27, g.ground + 0.035), rx: g.len(0.04), ry: g.len(0.022), stone)
        if count > 1 { g.ellipse(g.p(0.72, g.ground + 0.04), rx: g.len(0.032), ry: g.len(0.018), stone) }
    }

    private static func bush(_ g: Painter, x: CGFloat, blossoms: Bool) {
        let c = g.p(x, g.ground - 0.07)
        g.circle(CGPoint(x: c.x - g.len(0.04), y: c.y + g.len(0.01)), r: g.len(0.055), DSColor.leafDark)
        g.circle(CGPoint(x: c.x + g.len(0.04), y: c.y + g.len(0.01)), r: g.len(0.055), DSColor.leafDark)
        g.circle(c, r: g.len(0.065), DSColor.leaf)
        if blossoms {
            g.flower(CGPoint(x: c.x - g.len(0.03), y: c.y - g.len(0.02)), r: g.len(0.022), petal: DSColor.blossomPink)
            g.flower(CGPoint(x: c.x + g.len(0.04), y: c.y + g.len(0.01)), r: g.len(0.022), petal: DSColor.blossomWhite)
        }
    }

    // MARK: Cosmetics (after the last stage; they only add life)

    private static func drawCosmetics(_ g: Painter, element: GrowingElement, cosmetics: [GrowthCosmetic]) {
        for cosmetic in cosmetics {
            switch cosmetic {
            case .butterfly:
                g.butterfly(g.p(0.76, 0.3), r: g.len(0.05))
            case .fruit:
                let berries: [CGPoint] = element == .tree
                    ? [g.p(0.42, 0.34), g.p(0.58, 0.3), g.p(0.5, 0.42), g.p(0.62, 0.42)]
                    : [g.p(0.37, g.ground - 0.01), g.p(0.63, g.ground - 0.01), g.p(0.5, g.ground + 0.01)]
                for berry in berries { g.circle(berry, r: g.len(0.017), DSColor.fruit) }
            case .sparkles:
                g.sparkle(g.p(0.22, 0.3), r: g.len(0.04), DSColor.blossomYellow)
                g.sparkle(g.p(0.8, 0.52), r: g.len(0.03), DSColor.blossomYellow)
                g.sparkle(g.p(0.3, 0.55), r: g.len(0.025), DSColor.blossomWhite)
            }
        }
    }
}
