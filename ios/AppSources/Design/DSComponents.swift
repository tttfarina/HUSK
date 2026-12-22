import SwiftUI

// Design system, part 4: reusable components. Cards, buttons, chips, ring, section header.
// Every tappable element is at least 44 pt high, text follows Dynamic Type, nothing is cut at the largest sizes
// (labels wrap), and press animations are dropped when "Reduce motion" is on.

// MARK: - Card

/// A very rounded surface that holds one idea.
struct Card<Content: View>: View {
    private let tint: Color?
    private let padding: CGFloat
    private let content: Content

    init(tint: Color? = nil, padding: CGFloat = DSSpace.l, @ViewBuilder content: () -> Content) {
        self.tint = tint
        self.padding = padding
        self.content = content()
    }

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: DSRadius.m, style: .continuous).fill(tint ?? DSColor.surface))
            .dsShadow()
    }
}

// MARK: - SoftButton

enum SoftButtonKind {
    /// Filled with the accent colour: the one main action of a screen.
    case primary
    /// Soft fill, for the other actions.
    case secondary
}

struct SoftButtonStyle: ButtonStyle {
    let kind: SoftButtonKind
    var fillsWidth = true
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(DSFont.bodyEmphasis)
            .multilineTextAlignment(.center)
            .foregroundStyle(kind == .primary ? DSColor.onAccent : DSColor.accentText)
            .padding(.horizontal, DSSpace.xl)
            .padding(.vertical, DSSpace.m)
            .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: 48)
            .background(
                Capsule().fill(kind == .primary ? DSColor.accent : DSColor.accentSoft))
            .opacity(isEnabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(reduceMotion ? nil : .spring(duration: 0.25, bounce: 0.3), value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

/// A rounded, soft button with an optional symbol.
struct SoftButton: View {
    let title: LocalizedStringKey
    var systemImage: String?
    var kind: SoftButtonKind = .primary
    var fillsWidth = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            if let systemImage {
                Label(title, systemImage: systemImage)
            } else {
                Text(title)
            }
        }
        .buttonStyle(SoftButtonStyle(kind: kind, fillsWidth: fillsWidth))
    }
}

// MARK: - Chip

/// A capsule label: a filter, a quick answer, a tag. Put it in a `Button` when it can be tapped.
struct Chip: View {
    private let label: Text
    private let systemImage: String?
    private let isSelected: Bool
    private let tint: Color?

    init(_ key: LocalizedStringKey, systemImage: String? = nil, isSelected: Bool = false, tint: Color? = nil) {
        self.label = Text(key)
        self.systemImage = systemImage
        self.isSelected = isSelected
        self.tint = tint
    }

    init(verbatim: String, systemImage: String? = nil, isSelected: Bool = false, tint: Color? = nil) {
        self.label = Text(verbatim)
        self.systemImage = systemImage
        self.isSelected = isSelected
        self.tint = tint
    }

    var body: some View {
        HStack(spacing: DSSpace.xs + 2) {
            if let systemImage {
                Image(systemName: systemImage).accessibilityHidden(true)
            }
            label.multilineTextAlignment(.leading)
        }
        .font(DSFont.callout)
        .foregroundStyle(isSelected ? DSColor.onAccent : DSColor.textPrimary)
        .padding(.horizontal, DSSpace.l - 2)
        .padding(.vertical, DSSpace.s)
        .frame(minHeight: DSMetrics.minTap)
        .background(Capsule().fill(isSelected ? DSColor.accent : (tint ?? DSColor.surface)))
        .overlay(Capsule().stroke(DSColor.separator, lineWidth: isSelected ? 0 : 1))
        .contentShape(Capsule())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - ProgressRing

/// A circular progress with something in the middle. Fills with a soft spring, or at once with "Reduce motion".
/// With `label` set, it is one element for VoiceOver (label + value); without, the centre content is read as is.
struct ProgressRing<Center: View>: View {
    let fraction: Double
    var lineWidth: CGFloat = 14
    var tint: Color = DSColor.accent
    var track: Color = DSColor.separator
    var animation: Animation? = .smooth(duration: 0.6)
    var label: LocalizedStringKey?
    var value: Text?
    private let center: Center
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        fraction: Double, lineWidth: CGFloat = 14, tint: Color = DSColor.accent, track: Color = DSColor.separator,
        animation: Animation? = .smooth(duration: 0.6), label: LocalizedStringKey? = nil, value: Text? = nil,
        @ViewBuilder center: () -> Center
    ) {
        self.fraction = fraction
        self.lineWidth = lineWidth
        self.tint = tint
        self.track = track
        self.animation = animation
        self.label = label
        self.value = value
        self.center = center()
    }

    private var clamped: Double { min(1, max(0, fraction.isFinite ? fraction : 0)) }

    var body: some View {
        let ring = ZStack {
            // Inset by half the line, so the stroke stays inside the square it is given.
            Circle().inset(by: lineWidth / 2).stroke(track.opacity(0.6), lineWidth: lineWidth)
            Circle().inset(by: lineWidth / 2)
                .trim(from: 0, to: clamped)
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : animation, value: clamped)
            center
                .padding(lineWidth + DSSpace.s)
        }
        .aspectRatio(1, contentMode: .fit)

        if let label {
            ring
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(label))
                .accessibilityValue(value ?? Text(verbatim: "\(Int((clamped * 100).rounded())) %"))
        } else {
            ring
        }
    }
}

extension ProgressRing where Center == EmptyView {
    init(fraction: Double, lineWidth: CGFloat = 14, tint: Color = DSColor.accent) {
        self.init(fraction: fraction, lineWidth: lineWidth, tint: tint) { EmptyView() }
    }
}

// MARK: - SectionHeader

/// The title of a group: a small symbol, a title and an optional count. Announced as a header.
struct SectionHeader: View {
    let title: LocalizedStringKey
    var systemImage: String?
    var count: Int?
    var tint: Color = DSColor.accentText

    var body: some View {
        HStack(spacing: DSSpace.s) {
            if let systemImage {
                Image(systemName: systemImage)
                    .foregroundStyle(tint)
                    .accessibilityHidden(true)
            }
            Text(title)
                .font(DSFont.headline)
                .foregroundStyle(DSColor.textPrimary)
                .multilineTextAlignment(.leading)
            Spacer(minLength: DSSpace.s)
            if let count {
                Text("\(count)")
                    .font(DSFont.footnote.monospacedDigit())
                    .foregroundStyle(DSColor.textSecondary)
                    .padding(.horizontal, DSSpace.s)
                    .padding(.vertical, DSSpace.xs)
                    .background(Capsule().fill(DSColor.surfaceMuted))
            }
        }
        .frame(minHeight: DSMetrics.minTap - DSSpace.s, alignment: .leading)
        .textCase(nil)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}
