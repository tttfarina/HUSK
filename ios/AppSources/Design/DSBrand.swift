import SwiftUI

// Design system, part 5: the star and the heads of the screens (Figma "App Iphone", Page 1).

/// The outlined star on its disc: the face of the assistant's answers.
struct StarBadge: View {
    var size: CGFloat = 30

    var body: some View {
        Circle()
            .fill(DSColor.accent)
            .overlay {
                SparkleShape()
                    .stroke(DSColor.star, style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
                    .frame(width: size * 0.46, height: size * 0.46)
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

// MARK: - Head of a screen

/// Small capitals, a big title, one quiet sentence.
struct ScreenIntro: View {
    let eyebrow: Text
    let title: Text
    let subtitle: Text

    var body: some View {
        VStack(alignment: .leading, spacing: DSSpace.xs) {
            Eyebrow(text: eyebrow)
            title
                .font(DSFont.screenTitle)
                .foregroundStyle(DSColor.textPrimary)
                .minimumScaleFactor(0.6)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            subtitle
                .font(DSFont.footnote)
                .foregroundStyle(DSColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Small spaced capitals.
struct Eyebrow: View {
    let text: Text
    var color: Color = DSColor.accentText

    var body: some View {
        text
            .font(DSFont.eyebrow)
            .kerning(1.1)
            .textCase(.uppercase)
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The tinted square that carries the symbol of a task.
struct IconTile: View {
    let systemImage: String
    var ink: Color = DSColor.accentText
    var fill: Color = DSColor.accentSoft
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 36

    var body: some View {
        Image(systemName: systemImage)
            .font(DSFont.callout)
            .foregroundStyle(ink)
            .frame(width: side, height: side)
            .background(RoundedRectangle(cornerRadius: DSRadius.s, style: .continuous).fill(fill))
            .accessibilityHidden(true)
    }
}
