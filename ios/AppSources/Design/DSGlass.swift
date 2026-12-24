import SwiftUI

// Design system: the glass of a panel laid over the screen. Apple's own Liquid Glass when the phone (iOS 26) and the
// compiler (Xcode 26) both have it; otherwise a thin material that catches the light on its edge.

struct DSGlass<Outline: InsettableShape>: View {
    let shape: Outline
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            Color.clear.glassEffect(.regular, in: shape)
        } else {
            imitation
        }
        #else
        imitation
        #endif
    }

    private var imitation: some View {
        let isDark = colorScheme == .dark
        let sheen = LinearGradient(
            colors: [.white.opacity(isDark ? 0.14 : 0.45), .white.opacity(isDark ? 0.02 : 0.08)],
            startPoint: .top, endPoint: .bottom)
        let edge = LinearGradient(
            colors: [.white.opacity(isDark ? 0.55 : 0.95), .white.opacity(isDark ? 0.08 : 0.3)],
            startPoint: .topLeading, endPoint: .bottomTrailing)
        return shape.fill(.ultraThinMaterial)
            .overlay(shape.fill(sheen))
            .overlay(shape.strokeBorder(edge, lineWidth: DSMetrics.hairline))
    }
}
