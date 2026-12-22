import SwiftUI
import AdaptationCore

/// The simple gauge of a day (light / balanced / busy) with, when the day is busy, a kind sentence and an offer to move
/// one task. Never blocking, never red: the colour does not change with the level, the words and the icon do.
struct DayLoadView: View {
    let load: DayLoad
    let adaptation: AdaptationServices
    /// A flexible task can be moved: the offer is shown. Otherwise only the sentence.
    let canLighten: Bool
    /// A demanding block is followed too closely by another one.
    let suggestsBreak: Bool
    let onLighten: () -> Void

    private var levelKey: LocalizedStringKey {
        switch load.level {
        case .light: return "day.load.light"
        case .balanced: return "day.load.balanced"
        case .heavy: return "day.load.heavy"
        }
    }

    private var icon: String {
        switch load.level {
        case .light: return "circle"
        case .balanced: return "circle.lefthalf.filled"
        case .heavy: return "circle.fill"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: icon).foregroundStyle(Color.accentColor).accessibilityHidden(true)
                Text(levelKey).font(.subheadline.weight(.semibold))
                Spacer(minLength: 0)
            }
            ProgressView(value: Double(load.barPercent), total: 100)
                .accessibilityHidden(true)
            if load.level == .heavy {
                Text(adaptation.text(canLighten ? AdaptationMessage.loadHeavy : AdaptationMessage.loadHeavyNothing))
                    .font(.callout)
                if canLighten {
                    Button(action: onLighten) {
                        Label("day.load.lighten", systemImage: "arrow.right.circle")
                            .frame(minHeight: 44)
                    }
                }
            }
            if suggestsBreak {
                Text(adaptation.text(AdaptationMessage.restAfterDemanding))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 14))
        .padding(.horizontal)
        .padding(.bottom, 6)
        .accessibilityElement(children: .contain)
    }
}
