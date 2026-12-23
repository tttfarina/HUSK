import SwiftUI
import PlannerCore

/// "My energy": how much of the day is shown. Three levels, changed in one tap, never a judgement.
/// When the labels do not fit (large text), only the chosen level keeps its word; at the largest sizes they stack.
struct EnergyPicker: View {
    @Binding var level: FocusLevel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: DSSpace.s) {
            Text("energy.title")
                .font(DSFont.footnote)
                .foregroundStyle(DSColor.textSecondary)
                .accessibilityAddTraits(.isHeader)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 2) { options(showsAllLabels: true) }
                HStack(spacing: 2) { options(showsAllLabels: false) }
                VStack(spacing: 2) { options(showsAllLabels: true) }
            }
            .padding(3)
            .background(
                RoundedRectangle(cornerRadius: DSRadius.m, style: .continuous).fill(DSColor.surfaceMuted))
        }
    }

    private func options(showsAllLabels: Bool) -> some View {
        ForEach(FocusLevel.allCases) { item in
            let isSelected = item == level
            Button {
                withAnimation(reduceMotion ? nil : DSMotion.calm) { level = item }
            } label: {
                HStack(spacing: DSSpace.s) {
                    Image(systemName: item.systemImage)
                        .font(DSFont.icon)
                        .foregroundStyle(isSelected ? item.ink : DSColor.textSecondary)
                    if showsAllLabels || isSelected {
                        Text(item.titleKey)
                            .font(isSelected ? DSFont.bodyEmphasis : DSFont.body)
                            .foregroundStyle(isSelected ? DSColor.textPrimary : DSColor.textSecondary)
                    }
                }
                .padding(.horizontal, DSSpace.s)
                .frame(maxWidth: .infinity, minHeight: DSMetrics.minTap)
                .background {
                    if isSelected { Color.clear.dsPaper(radius: DSRadius.m - 2) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(item.titleKey))
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
    }
}

extension FocusLevel {
    var titleKey: LocalizedStringKey {
        switch self {
        case .low: return "energy.low"
        case .gentle: return "energy.gentle"
        case .full: return "energy.full"
        }
    }

    var systemImage: String {
        switch self {
        case .low: return "moon"
        case .gentle: return "sun.horizon"
        case .full: return "sun.max"
        }
    }

    var ink: Color {
        switch self {
        case .low: return DSColor.workInk
        case .gentle: return DSColor.shoppingInk
        case .full: return DSColor.houseworkInk
        }
    }
}
