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
