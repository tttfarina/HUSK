import SwiftUI
import ProgressCore

/// A soft scene: a sky that follows the moment of the day, two hills, and the growing element.
/// All drawn in code. The scene is one VoiceOver element: the caller gives its text alternative.
struct GrowthSceneView: View {
    let element: GrowingElement
    let stage: GrowthStage
    let cosmetics: [GrowthCosmetic]
    let pose: GrowthPose
    let moment: DSDayMoment
    /// False for an instant while the growth animation plays (the element then springs up to full size).
    var settled = true

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            ZStack(alignment: .bottom) {
                LinearGradient(
                    colors: [DSColor.skyTop(moment), DSColor.skyBottom(moment)], startPoint: .top, endPoint: .bottom)
                sky(width: w, height: h)
                Ellipse().fill(DSColor.grass)
                    .frame(width: w * 1.3, height: h * 0.34)
                    .offset(x: -w * 0.25, y: h * 0.14)
                Ellipse().fill(DSColor.grassFront)
                    .frame(width: w * 1.2, height: h * 0.3)
                    .offset(x: w * 0.3, y: h * 0.16)
                GrowthPlantView(element: element, stage: stage, cosmetics: cosmetics)
                    .frame(width: h, height: h)
                    .scaleEffect(settled ? 1 : 0.8, anchor: .bottom)
                    .opacity(settled ? 1 : 0.6)
                if pose == .resting {
                    Image(systemName: "moon.zzz.fill")
                        .font(.title2)
                        .foregroundStyle(DSColor.moon)
                        .padding(DSSpace.s)
                        .background(Circle().fill(Color.black.opacity(0.25)))
                        .position(x: w * 0.82, y: h * 0.2)
                }
            }
            .frame(width: w, height: h)
        }
        .aspectRatio(1.05, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: DSRadius.l, style: .continuous))
        .accessibilityElement(children: .ignore)
    }

    @ViewBuilder
    private func sky(width w: CGFloat, height h: CGFloat) -> some View {
        switch moment {
        case .morning:
            sun(at: CGPoint(x: w * 0.2, y: h * 0.4), radius: h * 0.07)
        case .day:
            sun(at: CGPoint(x: w * 0.8, y: h * 0.18), radius: h * 0.07)
        case .evening:
            sun(at: CGPoint(x: w * 0.82, y: h * 0.45), radius: h * 0.08)
        case .night:
            Circle().fill(DSColor.moon)
                .frame(width: h * 0.13, height: h * 0.13)
                .position(x: w * 0.78, y: h * 0.18)
            SparkleShape().fill(DSColor.moon.opacity(0.9))
                .frame(width: h * 0.04, height: h * 0.04).position(x: w * 0.2, y: h * 0.14)
            SparkleShape().fill(DSColor.moon.opacity(0.8))
                .frame(width: h * 0.03, height: h * 0.03).position(x: w * 0.4, y: h * 0.3)
            SparkleShape().fill(DSColor.moon.opacity(0.8))
                .frame(width: h * 0.03, height: h * 0.03).position(x: w * 0.9, y: h * 0.42)
        }
        if moment != .night {
            CloudShape().fill(DSColor.cloud.opacity(0.85))
                .frame(width: w * 0.24, height: h * 0.1).position(x: w * 0.3, y: h * 0.2)
            CloudShape().fill(DSColor.cloud.opacity(0.7))
                .frame(width: w * 0.18, height: h * 0.08).position(x: w * 0.62, y: h * 0.36)
        }
    }

    private func sun(at point: CGPoint, radius: CGFloat) -> some View {
        ZStack {
            Circle().fill(DSColor.sun.opacity(0.3)).frame(width: radius * 3, height: radius * 3)
            Circle().fill(DSColor.sun).frame(width: radius * 2, height: radius * 2)
        }
        .position(point)
    }
}
