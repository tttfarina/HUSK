import SwiftUI

/// The small illustrations of the empty states, drawn in code. Decorative: the text next to them says it all.
enum DSIllustration {
    case sun, sprout, clock, tray, calendar

    fileprivate var background: Color {
        switch self {
        case .sun: return DSColor.morning
        case .sprout: return DSColor.anytime
        case .clock: return DSColor.afternoon
        case .tray: return DSColor.other
        case .calendar: return DSColor.shopping
        }
    }
}

struct IllustrationView: View {
    let kind: DSIllustration
    var size: CGFloat = 120

    var body: some View {
        ZStack {
            Circle().fill(kind.background)
            drawing
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var drawing: some View {
        switch kind {
        case .sun:
            ZStack {
                ForEach(0..<8, id: \.self) { index in
                    Capsule()
                        .fill(DSColor.sun)
                        .frame(width: size * 0.05, height: size * 0.13)
                        .offset(y: -size * 0.3)
                        .rotationEffect(.degrees(Double(index) * 45))
                }
                Circle().fill(DSColor.sun).frame(width: size * 0.34, height: size * 0.34)
            }
        case .sprout:
            ZStack {
                Capsule().fill(DSColor.stem).frame(width: size * 0.04, height: size * 0.3).offset(y: size * 0.05)
                LeafShape().fill(DSColor.leaf).frame(width: size * 0.16, height: size * 0.26)
                    .rotationEffect(.degrees(-55), anchor: .bottom).offset(x: -size * 0.1, y: -size * 0.1)
                LeafShape().fill(DSColor.leafDark).frame(width: size * 0.16, height: size * 0.26)
                    .rotationEffect(.degrees(55), anchor: .bottom).offset(x: size * 0.1, y: -size * 0.1)
                Ellipse().fill(DSColor.soil).frame(width: size * 0.4, height: size * 0.12).offset(y: size * 0.2)
            }
        case .clock:
            ZStack {
                Circle().fill(DSColor.surface).frame(width: size * 0.5, height: size * 0.5)
                Capsule().fill(DSColor.accent).frame(width: size * 0.035, height: size * 0.16).offset(y: -size * 0.06)
                Capsule().fill(DSColor.textPrimary).frame(width: size * 0.035, height: size * 0.11)
                    .offset(y: -size * 0.04).rotationEffect(.degrees(100), anchor: .center)
            }
        case .tray:
            ZStack {
                RoundedRectangle(cornerRadius: size * 0.08, style: .continuous)
                    .fill(DSColor.surface).frame(width: size * 0.5, height: size * 0.3)
                RoundedRectangle(cornerRadius: size * 0.04, style: .continuous)
                    .fill(DSColor.separator).frame(width: size * 0.22, height: size * 0.05).offset(y: -size * 0.04)
            }
        case .calendar:
            ZStack {
                RoundedRectangle(cornerRadius: size * 0.08, style: .continuous)
                    .fill(DSColor.surface).frame(width: size * 0.46, height: size * 0.46)
                RoundedRectangle(cornerRadius: size * 0.08, style: .continuous)
                    .fill(DSColor.accent).frame(width: size * 0.46, height: size * 0.14).offset(y: -size * 0.16)
                Circle().fill(DSColor.accentSoft).frame(width: size * 0.12, height: size * 0.12).offset(y: size * 0.05)
            }
        }
    }
}

/// An illustration, one sentence and, if needed, one action. Never an error tone: an empty screen is a calm place.
struct EmptyState: View {
    let illustration: DSIllustration
    let title: LocalizedStringKey
    var message: LocalizedStringKey?
    var actionTitle: LocalizedStringKey?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: DSSpace.m) {
            IllustrationView(kind: illustration)
            Text(title)
                .font(DSFont.title3)
                .foregroundStyle(DSColor.textPrimary)
                .multilineTextAlignment(.center)
            if let message {
                Text(message)
                    .font(DSFont.body)
                    .foregroundStyle(DSColor.textSecondary)
                    .multilineTextAlignment(.center)
            }
            if let actionTitle, let action {
                SoftButton(title: actionTitle, kind: .secondary, fillsWidth: false, action: action)
                    .padding(.top, DSSpace.s)
            }
        }
        .padding(DSSpace.xl)
        .frame(maxWidth: .infinity)
        // The text is the alternative of the illustration. The action stays a separate button.
        .accessibilityElement(children: action == nil ? .combine : .contain)
    }
}
