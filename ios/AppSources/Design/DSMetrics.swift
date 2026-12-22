import SwiftUI

// Design system, part 2: typography, spacing and shapes. Sizes come from Dynamic Type styles only
// (never a fixed point size); the design is the rounded system face. Spacing sits on a 4 / 8 pt grid.

enum DSFont {
    static let largeTitle = Font.system(.largeTitle, design: .rounded, weight: .bold)
    static let title = Font.system(.title, design: .rounded, weight: .bold)
    static let title2 = Font.system(.title2, design: .rounded, weight: .semibold)
    static let title3 = Font.system(.title3, design: .rounded, weight: .semibold)
    static let headline = Font.system(.headline, design: .rounded, weight: .semibold)
    static let body = Font.system(.body, design: .rounded)
    static let bodyEmphasis = Font.system(.body, design: .rounded, weight: .semibold)
    static let callout = Font.system(.callout, design: .rounded)
    static let subheadline = Font.system(.subheadline, design: .rounded)
    static let footnote = Font.system(.footnote, design: .rounded)
    static let caption = Font.system(.caption, design: .rounded)
    /// Big figures (ring centre, statistics). Digits keep a steady width.
    static let figure = Font.system(.largeTitle, design: .rounded, weight: .semibold).monospacedDigit()
    static let figureSmall = Font.system(.title2, design: .rounded, weight: .semibold).monospacedDigit()
}

enum DSSpace {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
}

enum DSRadius {
    static let s: CGFloat = 12
    static let m: CGFloat = 20
    static let l: CGFloat = 28
}

enum DSMetrics {
    /// Smallest size of anything that can be tapped (points).
    static let minTap: CGFloat = 44
}

extension View {
    /// A soft, light shadow (the only one of the app).
    func dsShadow() -> some View {
        shadow(color: Color.black.opacity(0.08), radius: 12, x: 0, y: 4)
    }

    /// The screen background of the app, under lists and scroll views too.
    func dsScreenBackground() -> some View {
        scrollContentBackground(.hidden)
            .background(DSColor.background.ignoresSafeArea())
    }

    /// A list row drawn as a rounded card, with a little air between rows.
    func dsListCard(tint: Color? = nil) -> some View {
        listRowInsets(EdgeInsets(top: 4, leading: DSSpace.l, bottom: 4, trailing: DSSpace.l))
            .listRowSeparator(.hidden)
            .listRowBackground(
                RoundedRectangle(cornerRadius: DSRadius.m, style: .continuous)
                    .fill(tint ?? DSColor.surface)
                    .padding(.horizontal, DSSpace.l)
                    .padding(.vertical, 2))
    }

    /// A list row with no card (headers, illustrations).
    func dsListPlain() -> some View {
        listRowInsets(EdgeInsets(top: DSSpace.s, leading: DSSpace.l, bottom: DSSpace.s, trailing: DSSpace.l))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}
