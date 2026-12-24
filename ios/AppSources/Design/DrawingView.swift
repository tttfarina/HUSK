import SwiftUI

/// The small flat drawings of the app. Their shapes are in `DrawingData`, generated from the design.
enum DrawingKind: Hashable {
    /// Two-tone object, 32 × 32.
    case icon
    /// Line symbol in the colour of the text, 24 × 24.
    case line
    /// A dish seen from above.
    case dish
}

/// One shape of a drawing: a fill, or a line when `width` is set.
struct DrawnShape {
    let path: Path
    let colour: String
    let width: CGFloat?
}

enum DrawingStore {
    private static var cache: [String: [DrawnShape]] = [:]

    static func shapes(_ name: String, _ kind: DrawingKind) -> [DrawnShape] {
        switch kind {
        case .icon: return read("i." + name, DrawingData.icons[name] ?? DrawingData.icons["star"])
        case .line: return read("l." + name, DrawingData.lines[name])
        case .dish: return read("d." + name, DrawingData.dishes[name] ?? DrawingData.dishes["nul"])
        }
    }

    /// A falling petal, a leaf, a bat: drawn around (0, 0).
    static func season(_ name: String) -> Path {
        read("s." + name, DrawingData.season[name]).first?.path ?? Path()
    }

    /// Main thread only: views and canvases draw there.
    private static func read(_ key: String, _ text: String?) -> [DrawnShape] {
        if let known = cache[key] { return known }
        let shapes = (text ?? "").split(separator: ";").compactMap(shape)
        cache[key] = shapes
        return shapes
    }

    private static func shape(_ layer: Substring) -> DrawnShape? {
        let parts = layer.split(separator: "|", maxSplits: 1)
        guard parts.count == 2 else { return nil }
        let style = parts[0].split(separator: "/")
        guard let colour = style.first else { return nil }
        let width = style.count > 1 ? Double(style[1]).map { CGFloat($0) } : nil
        return DrawnShape(path: path(parts[1]), colour: String(colour), width: width)
    }

    /// Reads absolute M, L, C and Z commands.
    private static func path(_ text: Substring) -> Path {
        var path = Path()
        var command: Character = "M"
        var numbers: [CGFloat] = []
        func flush() {
            switch command {
            case "M" where numbers.count >= 2: path.move(to: CGPoint(x: numbers[0], y: numbers[1]))
            case "L" where numbers.count >= 2: path.addLine(to: CGPoint(x: numbers[0], y: numbers[1]))
            case "C" where numbers.count >= 6:
                path.addCurve(
                    to: CGPoint(x: numbers[4], y: numbers[5]), control1: CGPoint(x: numbers[0], y: numbers[1]),
                    control2: CGPoint(x: numbers[2], y: numbers[3]))
            default: return
            }
            numbers.removeAll(keepingCapacity: true)
        }
        var number = ""
        func closeNumber() {
            if let value = Double(number) { numbers.append(CGFloat(value)) }
            number = ""
            if numbers.count == (command == "C" ? 6 : 2) { flush() }
        }
        for character in text {
            switch character {
            case "M", "L", "C":
                closeNumber()
                numbers.removeAll(keepingCapacity: true)
                command = character
            case "Z":
                closeNumber()
                path.closeSubpath()
            case " ", ",": closeNumber()
            default: number.append(character)
            }
        }
        closeNumber()
        return path
    }
}

/// One drawing. Decoration only: the words beside it are what VoiceOver reads.
struct Drawing: View {
    let name: String
    var kind: DrawingKind = .icon
    var size: CGFloat = 20
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1

    init(_ name: String, _ kind: DrawingKind = .icon, size: CGFloat = 20) {
        self.name = name
        self.kind = kind
        self.size = size
    }

    var body: some View {
        let side = size * min(max(scale, 0.9), 1.7)
        Canvas { context, canvas in
            Self.draw(name, kind, in: CGRect(origin: .zero, size: canvas), context: context)
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }

    static func draw(_ name: String, _ kind: DrawingKind, in rect: CGRect, context: GraphicsContext) {
        let box: CGRect
        switch kind {
        case .icon: box = CGRect(x: 0, y: 0, width: 32, height: 32)
        case .line: box = CGRect(x: 0, y: 0, width: 24, height: 24)
        case .dish:
            box = name == "las" || name == "rac"
                ? CGRect(x: 18, y: 0, width: 124, height: 124) : CGRect(x: 29, y: 11, width: 102, height: 102)
        }
        var inner = context
        let scale = min(rect.width / box.width, rect.height / box.height)
        inner.translateBy(x: rect.midX, y: rect.midY)
        inner.scaleBy(x: scale, y: scale)
        inner.translateBy(x: -box.midX, y: -box.midY)
        for shape in DrawingStore.shapes(name, kind) {
            let shading: GraphicsContext.Shading = shape.colour == "c" ? .foreground : .color(colour(shape.colour))
            if let width = shape.width {
                inner.stroke(
                    shape.path, with: shading, style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            } else {
                inner.fill(shape.path, with: shading)
            }
        }
    }

    private static func colour(_ code: String) -> Color {
        switch code {
        case "a": return DSColor.flame
        case "a2": return DSColor.flameDeep
        case "n0": return DSColor.clay0
        case "n1": return DSColor.clay1
        case "n2": return DSColor.clay2
        case "n3": return DSColor.clay3
        case "n4": return DSColor.clay4
        case "n5": return DSColor.clay5
        default:
            let digits = code.hasPrefix("#") ? String(code.dropFirst()) : code
            return Color(hex: UInt32(digits.prefix(6), radix: 16) ?? 0x9B9388)
        }
    }
}
