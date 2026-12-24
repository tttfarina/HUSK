import SwiftUI
import ProfileCore

/// Light things that fall at the very top of the screen, by season. Never over the content: they fade out at once.
struct SeasonView: View {
    @SwiftUI.AppStorage("season.isOn") private var isOn = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var scheme
    private let season = Season.current(on: Date())

    var body: some View {
        if isOn, season != .none, !reduceMotion, !reduceTransparency {
            TimelineView(.animation(minimumInterval: 1 / 30)) { timeline in
                Canvas { context, size in
                    draw(context, size, timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 86_400))
                }
            }
            .frame(height: 130)
            .mask(LinearGradient(colors: [.black, .black.opacity(0)], startPoint: .top, endPoint: .bottom))
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private struct Kind { let count: Int, fall: Double, drawing: String?, color: Color }

    private var kind: Kind {
        switch season {
        case .none: return Kind(count: 0, fall: 0, drawing: nil, color: .clear)
        case .christmas:
            return Kind(count: 9, fall: 17, drawing: nil, color: scheme == .dark ? .white : Color(hex: 0xA9B7C4))
        case .spring: return Kind(count: 7, fall: 15, drawing: "petal", color: Color(hex: 0xDDB3B0))
        case .autumn: return Kind(count: 6, fall: 19, drawing: "leaf", color: Color(hex: 0xC08A55))
        case .summer: return Kind(count: 9, fall: -5, drawing: nil, color: Color(hex: 0xE3BE62))
        case .halloween: return Kind(count: 2, fall: 0, drawing: "bat", color: DSColor.clay1)
        }
    }

    /// The same place for the same index: nothing is stored.
    private func chance(_ index: Int, _ salt: Double) -> Double {
        let value = sin(Double(index) * 12.9898 + salt * 78.233) * 43758.5453
        return value - value.rounded(.down)
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize, _ time: Double) {
        let kind = kind
        for index in 0..<kind.count {
            let depth = 0.5 + chance(index, 1) * 0.5
            let span = Double(size.height) + 40
            var y = chance(index, 2) * span + time * kind.fall * depth
            y = y.truncatingRemainder(dividingBy: span)
            if y < 0 { y += span }
            let sway = sin(time * (0.5 + depth * 0.4) + Double(index) * 2) * 14
            var x = chance(index, 3) * Double(size.width) + sway
            if season == .halloween {
                x = (chance(index, 3) * Double(size.width) + time * 16 * depth)
                    .truncatingRemainder(dividingBy: Double(size.width) + 60) - 30
                y = 34 + chance(index, 2) * 40 + sin(time * 1.4 + Double(index) * 3) * 8
            }
            var one = context
            one.translateBy(x: x, y: y - 20)
            one.opacity = season == .summer ? 0.35 + 0.45 * abs(sin(time * 0.9 + Double(index))) : 0.75 * depth
            guard let name = kind.drawing else {
                let radius = 1.2 + 1.6 * depth
                one.fill(
                    Path(ellipseIn: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2)),
                    with: .color(kind.color))
                continue
            }
            one.rotate(by: .radians(season == .halloween ? 0 : time * 0.5 * depth + Double(index)))
            let flap = season == .halloween ? 0.75 + 0.25 * sin(time * 9 + Double(index)) : 1
            one.scaleBy(x: 0.5 * depth, y: 0.5 * depth * flap)
            one.fill(DrawingStore.season(name), with: .color(kind.color))
        }
    }
}
