import SwiftUI

// Design system, part 2: typography, spacing, shapes and motion. Sizes come from Dynamic Type styles only
// (never a fixed point size). Hierarchy comes from size and space: big text is light, small titles are semibold.
// Spacing sits on a 4 / 8 pt grid.

enum DSFont {
    static let largeTitle = Font.system(.largeTitle, weight: .light)
    static let title = Font.system(.title, weight: .light)
    static let title2 = Font.system(.title2, weight: .regular)
    static let title3 = Font.system(.title3, weight: .regular)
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
}

enum DSRadius {
    static let s: CGFloat = 6
    static let m: CGFloat = 10
    static let l: CGFloat = 16
}

enum DSMetrics {
    /// Smallest size of anything that can be tapped (points).
    static let minTap: CGFloat = 44
    static let hairline: CGFloat = 1
}

enum DSMotion {
    /// The only curve of the app: calm, never a bounce. Callers drop it when "Reduce motion" is on.
    static let calm = Animation.easeInOut(duration: 0.24)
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

    /// A list row on the paper itself, between two hairlines. `tint` gives it a wash instead.
    func dsListCard(tint: Color? = nil) -> some View {
        listRowInsets(EdgeInsets(top: 4, leading: DSSpace.l, bottom: 4, trailing: DSSpace.l))
            .listRowSeparator(tint == nil ? .visible : .hidden)
            .listRowSeparatorTint(DSColor.separator)
            .listRowBackground(
                RoundedRectangle(cornerRadius: DSRadius.s, style: .continuous)
                    .fill(tint ?? Color.clear)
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
