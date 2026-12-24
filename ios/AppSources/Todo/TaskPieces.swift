import SwiftUI
import TaskCore

/// A round check. Its outline stays visible (3:1), the fill is the quiet accent.
struct CheckMark: View {
    let isDone: Bool

    var body: some View {
        Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
            .font(DSFont.iconLarge)
            .foregroundStyle(isDone ? DSColor.done : DSColor.control)
            .accessibilityHidden(true)
    }
}

/// The symbol and the name of a category, in its own ink.
struct CategoryLabel: View {
    let domain: TaskDomain

    var body: some View {
        HStack(spacing: DSSpace.xs + 2) {
            Image(systemName: domain.systemImage).fontWeight(.light).accessibilityHidden(true)
            Text(domain.titleKey)
        }
        .font(DSFont.footnote)
        .foregroundStyle(domain.ink)
    }
}
