import SwiftUI

// Design system, part 3: original shapes drawn in code, shared by the avatar, the illustrations and the plants.
// No image file, no symbol of another app.

/// A pointed leaf standing along the vertical axis (base at the bottom centre, tip at the top centre).
struct LeafShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let w = rect.width
        path.move(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: rect.midX, y: rect.minY),
            control: CGPoint(x: rect.minX - w * 0.3, y: rect.midY))
        path.addQuadCurve(
            to: CGPoint(x: rect.midX, y: rect.maxY),
            control: CGPoint(x: rect.maxX + w * 0.3, y: rect.midY))
        path.closeSubpath()
        return path
    }
}

/// A drop: a point at the top, a round belly at the bottom.
struct DropShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let r = rect.width / 2
        let cy = rect.maxY - r
        let k = r * 0.5523
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addCurve(
            to: CGPoint(x: rect.maxX, y: cy),
            control1: CGPoint(x: rect.midX + r * 0.35, y: rect.minY + (cy - rect.minY) * 0.45),
            control2: CGPoint(x: rect.maxX, y: cy - r * 0.9))
        path.addCurve(
            to: CGPoint(x: rect.midX, y: rect.maxY),
            control1: CGPoint(x: rect.maxX, y: cy + k),
            control2: CGPoint(x: rect.midX + k, y: rect.maxY))
        path.addCurve(
            to: CGPoint(x: rect.minX, y: cy),
            control1: CGPoint(x: rect.midX - k, y: rect.maxY),
            control2: CGPoint(x: rect.minX, y: cy + k))
        path.addCurve(
            to: CGPoint(x: rect.midX, y: rect.minY),
            control1: CGPoint(x: rect.minX, y: cy - r * 0.9),
            control2: CGPoint(x: rect.midX - r * 0.35, y: rect.minY + (cy - rect.minY) * 0.45))
        path.closeSubpath()
        return path
    }
}

/// A fluffy cloud: three bumps on a rounded base.
struct CloudShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let w = rect.width
        let h = rect.height
        path.addRoundedRect(
            in: CGRect(x: rect.minX, y: rect.minY + h * 0.42, width: w, height: h * 0.58),
            cornerSize: CGSize(width: h * 0.29, height: h * 0.29))
        path.addEllipse(in: CGRect(x: rect.minX + w * 0.08, y: rect.minY + h * 0.2, width: w * 0.4, height: h * 0.5))
        path.addEllipse(in: CGRect(x: rect.minX + w * 0.3, y: rect.minY, width: w * 0.46, height: h * 0.62))
        path.addEllipse(in: CGRect(x: rect.minX + w * 0.55, y: rect.minY + h * 0.22, width: w * 0.38, height: h * 0.48))
        return path
    }
}

/// A five-point star with soft proportions.
struct StarShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let outer = min(rect.width, rect.height) / 2
        let inner = outer * 0.5
        for index in 0..<10 {
            let radius = index.isMultiple(of: 2) ? outer : inner
            let angle = (Double(index) * .pi / 5) - .pi / 2
            let point = CGPoint(x: center.x + CGFloat(cos(angle)) * radius, y: center.y + CGFloat(sin(angle)) * radius)
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }
}

/// A four-point sparkle.
struct SparkleShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let k = min(rect.width, rect.height) * 0.14
        path.move(to: CGPoint(x: c.x, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: c.y), control: CGPoint(x: c.x + k, y: c.y - k))
        path.addQuadCurve(to: CGPoint(x: c.x, y: rect.maxY), control: CGPoint(x: c.x + k, y: c.y + k))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: c.y), control: CGPoint(x: c.x - k, y: c.y + k))
        path.addQuadCurve(to: CGPoint(x: c.x, y: rect.minY), control: CGPoint(x: c.x - k, y: c.y - k))
        path.closeSubpath()
        return path
    }
}

/// A gentle curve from the left to the right of its rectangle. `bend` > 0 bends it downward (a smile or a closed
/// eye "u"), < 0 upward (a happy closed eye "n").
struct CurveShape: Shape {
    var bend: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.midY),
            control: CGPoint(x: rect.midX, y: rect.midY + rect.height * bend))
        return path
    }
}

/// An open smile: a flat top and a round bottom.
struct OpenMouthShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX, y: rect.minY),
            control: CGPoint(x: rect.midX, y: rect.maxY + rect.height))
        path.closeSubpath()
        return path
    }
}
