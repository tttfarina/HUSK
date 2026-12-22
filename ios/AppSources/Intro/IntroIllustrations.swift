import SwiftUI
import OnboardingCore
import ProfileCore

// Original illustrations of the introduction, drawn in code with the design system (no image file, no borrowed
// artwork). Decorative: the page text says everything, so they are hidden from VoiceOver by the page.
// Sizes are relative to the space given; nothing depends on the text size.

struct IntroIllustration: View {
    let page: IntroPage

    var body: some View {
        switch page {
        case .assistant: AssistantIllustration()
        case .calmDay: CalmDayIllustration()
        case .ownPace: OwnPaceIllustration()
        case .yourData: YourDataIllustration()
        }
    }
}

// MARK: - Shared

/// The rounded scene each drawing sits on.
private struct IntroBackdrop<Content: View>: View {
    let tint: Color
    @ViewBuilder let content: (CGSize) -> Content

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                RoundedRectangle(cornerRadius: DSRadius.l, style: .continuous).fill(tint)
                content(proxy.size)
            }
        }
    }
}

/// A slow, small up-and-down movement. None with "Reduce motion".
private struct Floating: ViewModifier {
    var distance: CGFloat = 5
    var delay: Double = 0
    @State private var up = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .offset(y: reduceMotion ? 0 : (up ? -distance : distance))
            .animation(
                reduceMotion ? nil : .easeInOut(duration: 2.4).repeatForever(autoreverses: true).delay(delay),
                value: up)
            .onAppear { up = true }
    }
}

private extension View {
    func floating(_ distance: CGFloat = 5, delay: Double = 0) -> some View {
        modifier(Floating(distance: distance, delay: delay))
    }
}

/// A line of text drawn as a rounded bar.
private func textLine(_ width: CGFloat, _ height: CGFloat, _ color: Color = DSColor.separator) -> some View {
    Capsule().fill(color).frame(width: width, height: height)
}

// MARK: - 1. Your assistant

private struct AssistantIllustration: View {
    var body: some View {
        IntroBackdrop(tint: DSColor.accentSoft) { size in
            let w = size.width
            ZStack {
                AssistantAvatar(look: .default, size: w * 0.42)
                    .floating(4)
                    .offset(x: 0, y: w * 0.04)

                // What the assistant says: a bubble with a few lines.
                bubble(width: w * 0.44, height: w * 0.2) {
                    VStack(alignment: .leading, spacing: w * 0.02) {
                        textLine(w * 0.3, w * 0.025)
                        textLine(w * 0.2, w * 0.025)
                    }
                }
                .offset(x: -w * 0.2, y: -w * 0.3)
                .floating(3, delay: 0.3)

                // What it proposes: a short list of steps, to approve.
                bubble(width: w * 0.46, height: w * 0.26) {
                    VStack(alignment: .leading, spacing: w * 0.025) {
                        step(w, done: true)
                        step(w, done: false)
                        step(w, done: false)
                    }
                }
                .offset(x: w * 0.2, y: w * 0.3)
                .floating(3, delay: 0.6)

                SparkleShape()
                    .fill(DSColor.avatarGold)
                    .frame(width: w * 0.1, height: w * 0.1)
                    .offset(x: w * 0.3, y: -w * 0.24)
                SparkleShape()
                    .fill(DSColor.avatarPink)
                    .frame(width: w * 0.06, height: w * 0.06)
                    .offset(x: -w * 0.34, y: w * 0.2)
            }
        }
    }

    private func bubble<Inner: View>(width: CGFloat, height: CGFloat, @ViewBuilder _ inner: () -> Inner) -> some View {
        inner()
            .frame(width: width, height: height)
            .background(RoundedRectangle(cornerRadius: DSRadius.s, style: .continuous).fill(DSColor.surface))
            .dsShadow()
    }

    private func step(_ w: CGFloat, done: Bool) -> some View {
        HStack(spacing: w * 0.02) {
            Circle()
                .fill(done ? DSColor.done : DSColor.surfaceMuted)
                .frame(width: w * 0.045, height: w * 0.045)
            textLine(w * 0.22, w * 0.022)
        }
    }
}

// MARK: - 2. A day without pressure

private struct CalmDayIllustration: View {
    var body: some View {
        IntroBackdrop(tint: DSColor.afternoon) { size in
            let w = size.width
            ZStack {
                // A soft sun.
                Circle()
                    .fill(DSColor.sun)
                    .frame(width: w * 0.16, height: w * 0.16)
                    .offset(x: -w * 0.3, y: -w * 0.3)
                    .floating(4)

                // The day as three soft blocks.
                VStack(spacing: w * 0.035) {
                    block(w, tint: DSColor.morning, length: 0.32, done: true)
                    block(w, tint: DSColor.anytime, length: 0.4, done: false)
                    block(w, tint: DSColor.evening, length: 0.26, done: false)
                }
                .offset(x: -w * 0.06, y: w * 0.04)

                // A timer ring, a third filled.
                ZStack {
                    Circle().stroke(DSColor.separator, lineWidth: w * 0.025)
                    Circle()
                        .trim(from: 0, to: 0.35)
                        .stroke(DSColor.accent, style: StrokeStyle(lineWidth: w * 0.025, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: w * 0.2, height: w * 0.2)
                .padding(w * 0.02)
                .background(Circle().fill(DSColor.surface))
                .dsShadow()
                .offset(x: w * 0.3, y: -w * 0.18)
                .floating(3, delay: 0.4)
            }
        }
    }

    private func block(_ w: CGFloat, tint: Color, length: CGFloat, done: Bool) -> some View {
        HStack(spacing: w * 0.03) {
            Circle()
                .stroke(done ? DSColor.done : DSColor.textSecondary.opacity(0.5), lineWidth: w * 0.012)
                .background(Circle().fill(done ? DSColor.done : Color.clear))
                .frame(width: w * 0.06, height: w * 0.06)
            textLine(w * length, w * 0.03, DSColor.textSecondary.opacity(0.35))
            Spacer(minLength: 0)
        }
        .padding(.horizontal, w * 0.04)
        .frame(width: w * 0.6, height: w * 0.12)
        .background(RoundedRectangle(cornerRadius: DSRadius.s, style: .continuous).fill(tint))
    }
}

// MARK: - 3. Your own pace

private struct OwnPaceIllustration: View {
    var body: some View {
        IntroBackdrop(tint: DSColor.anytime) { size in
            let w = size.width
            let h = size.height
            ZStack {
                // Hills.
                Ellipse()
                    .fill(DSColor.grass)
                    .frame(width: w * 1.1, height: h * 0.5)
                    .offset(x: -w * 0.25, y: h * 0.38)
                Ellipse()
                    .fill(DSColor.grassFront)
                    .frame(width: w * 0.9, height: h * 0.4)
                    .offset(x: w * 0.3, y: h * 0.42)

                // Little steps going up: each one is a day, none is ever taken away.
                ForEach(0..<4, id: \.self) { index in
                    Circle()
                        .fill(DSColor.surface.opacity(0.9))
                        .frame(width: w * 0.045, height: w * 0.045)
                        .offset(x: -w * 0.34 + CGFloat(index) * w * 0.09, y: h * 0.3 - CGFloat(index) * h * 0.06)
                }

                // A sprout with a small flower.
                ZStack {
                    Capsule()
                        .fill(DSColor.stem)
                        .frame(width: w * 0.03, height: h * 0.3)
                        .offset(y: h * 0.1)
                    LeafShape()
                        .fill(DSColor.leaf)
                        .frame(width: w * 0.1, height: h * 0.14)
                        .rotationEffect(.degrees(-55))
                        .offset(x: -w * 0.07, y: h * 0.07)
                    LeafShape()
                        .fill(DSColor.leafDark)
                        .frame(width: w * 0.1, height: h * 0.14)
                        .rotationEffect(.degrees(55))
                        .offset(x: w * 0.07, y: h * 0.12)
                    ForEach(0..<5, id: \.self) { petal in
                        Circle()
                            .fill(DSColor.blossomPink)
                            .frame(width: w * 0.06, height: w * 0.06)
                            .offset(y: -w * 0.05)
                            .rotationEffect(.degrees(Double(petal) * 72))
                    }
                    .offset(y: -h * 0.07)
                    Circle()
                        .fill(DSColor.blossomYellow)
                        .frame(width: w * 0.05, height: w * 0.05)
                        .offset(y: -h * 0.07)
                }
                .offset(x: w * 0.08, y: -h * 0.02)
                .floating(3)

                Circle()
                    .fill(DSColor.sun)
                    .frame(width: w * 0.12, height: w * 0.12)
                    .offset(x: w * 0.3, y: -h * 0.3)
            }
            .clipShape(RoundedRectangle(cornerRadius: DSRadius.l, style: .continuous))
        }
    }
}

// MARK: - 4. Your data, your choices

private struct YourDataIllustration: View {
    var body: some View {
        IntroBackdrop(tint: DSColor.evening) { size in
            let w = size.width
            ZStack {
                // The phone, where everything lives.
                RoundedRectangle(cornerRadius: w * 0.07, style: .continuous)
                    .fill(DSColor.surface)
                    .frame(width: w * 0.3, height: w * 0.52)
                    .overlay(
                        RoundedRectangle(cornerRadius: w * 0.07, style: .continuous)
                            .stroke(DSColor.separator, lineWidth: w * 0.012))
                    .overlay(
                        ShieldShape()
                            .fill(DSColor.done)
                            .frame(width: w * 0.13, height: w * 0.15)
                            .overlay(
                                Capsule()
                                    .fill(DSColor.surface)
                                    .frame(width: w * 0.02, height: w * 0.06)
                                    .rotationEffect(.degrees(40))
                                    .offset(x: w * 0.012, y: w * 0.004)))
                    .dsShadow()
                    .offset(x: -w * 0.18)

                // The optional online assistant: a cloud behind a dashed line and a switch that is yours.
                CloudShape()
                    .fill(DSColor.cloud)
                    .frame(width: w * 0.28, height: w * 0.18)
                    .offset(x: w * 0.27, y: -w * 0.2)
                    .floating(4)
                Path { path in
                    path.move(to: CGPoint(x: w * 0.5 - w * 0.03, y: w * 0.5 - w * 0.02))
                    path.addQuadCurve(
                        to: CGPoint(x: w * 0.5 + w * 0.2, y: w * 0.5 - w * 0.12),
                        control: CGPoint(x: w * 0.5 + w * 0.06, y: w * 0.5 + w * 0.02))
                }
                .stroke(DSColor.textSecondary.opacity(0.6), style: StrokeStyle(lineWidth: w * 0.012, dash: [w * 0.02, w * 0.02]))
                .frame(width: w, height: w)

                switchView(w)
                    .offset(x: w * 0.27, y: w * 0.12)
            }
        }
    }

    /// A switch, off: you decide.
    private func switchView(_ w: CGFloat) -> some View {
        ZStack(alignment: .leading) {
            Capsule().fill(DSColor.surfaceMuted)
            Circle()
                .fill(DSColor.surface)
                .padding(w * 0.01)
                .dsShadow()
        }
        .frame(width: w * 0.2, height: w * 0.11)
        .overlay(Capsule().stroke(DSColor.separator, lineWidth: w * 0.01))
    }
}

/// A shield: flat top, pointed bottom.
private struct ShieldShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.18), control: CGPoint(x: rect.midX + rect.width * 0.3, y: rect.minY + rect.height * 0.12))
        path.addCurve(
            to: CGPoint(x: rect.midX, y: rect.maxY),
            control1: CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.62),
            control2: CGPoint(x: rect.midX + rect.width * 0.25, y: rect.maxY - rect.height * 0.12))
        path.addCurve(
            to: CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.18),
            control1: CGPoint(x: rect.midX - rect.width * 0.25, y: rect.maxY - rect.height * 0.12),
            control2: CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.62))
        path.addQuadCurve(to: CGPoint(x: rect.midX, y: rect.minY), control: CGPoint(x: rect.midX - rect.width * 0.3, y: rect.minY + rect.height * 0.12))
        path.closeSubpath()
        return path
    }
}
