import SwiftUI

// Design system, part 2: typography, spacing, shapes and motion. Sizes come from Dynamic Type styles only
// (never a fixed point size). One family, the system font: thin and large for titles, regular for the rest.
// One margin (24), one rhythm (4 / 8 pt).

enum DSFont {
    /// The title of a screen.
    static let screenTitle = Font.system(.largeTitle, weight: .regular)
    static let largeTitle = Font.system(.title, weight: .regular)
    static let title = Font.system(.title, weight: .light)
    static let title2 = Font.system(.title2, weight: .regular)
    /// The time that is left.
    static let clock = Font.system(.largeTitle, weight: .light).monospacedDigit()
    /// What the assistant says.
    static let voice = Font.system(.title2, weight: .light)
    /// The name of the task being written: the only letters with serifs.
    static let composer = Font.system(.title2, design: .serif, weight: .medium)
    static let title3 = Font.system(.title3, weight: .semibold)
    static let headline = Font.system(.subheadline, weight: .semibold)
    static let body = Font.system(.body)
    static let bodyEmphasis = Font.system(.body, weight: .semibold)
    static let callout = Font.system(.callout)
    static let subheadline = Font.system(.subheadline)
    static let footnote = Font.system(.footnote)
    static let caption = Font.system(.footnote)
    /// Big figures (ring centre, statistics). Digits keep a steady width.
    static let figure = Font.system(.largeTitle, weight: .light).monospacedDigit()
    static let figureSmall = Font.system(.title2, weight: .light).monospacedDigit()
    /// Line icons: a light weight draws strokes of about 1.5 pt.
    static let icon = Font.system(.body, weight: .light)
    static let iconLarge = Font.system(.title2, weight: .light)
}

enum DSSpace {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
    /// The margin of every screen.
    static let page: CGFloat = 24
}

enum DSRadius {
    static let s: CGFloat = 10
    static let m: CGFloat = 12
    static let l: CGFloat = 14
}

enum DSMetrics {
    static let dayCaptionGap: CGFloat = 3
    static let momentRadius: CGFloat = 16
    /// Smallest size of anything that can be tapped (points).
    static let minTap: CGFloat = 44
    static let hairline: CGFloat = 1
}

enum DSMotion {
    /// The only curve of the app: calm, never a bounce. Callers drop it when "Reduce motion" is on.
    static let calm = Animation.easeInOut(duration: 0.24)
    /// For something that opens or moves to its place: quick at first, then soft.
    static let settle = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.38)
}

extension View {
    /// A paper surface: a flat fill and a hairline, no shadow.
    func dsPaper(_ fill: Color = DSColor.surface, radius: CGFloat = DSRadius.l) -> some View {
        background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(fill))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(DSColor.separator, lineWidth: DSMetrics.hairline))
    }

    /// The screen background of the app, under lists and scroll views too.
    func dsScreenBackground() -> some View {
        scrollContentBackground(.hidden)
            .background(DSColor.background.ignoresSafeArea())
    }
}
