import SwiftUI
import ProfileCore
import VoiceCore

/// What covers the conversation while the microphone is open: the assistant in a halo of its own colours that follows
/// the voice, the words as they are understood, cancel and done. Silence ends the dictation by itself.
struct VoiceListeningView: View {
    let controller: DictationController
    let look: AssistantLook
    let transcript: String

    private var isFinishing: Bool { controller.state == .finishing }

    var body: some View {
        VStack(spacing: DSSpace.xl) {
            Spacer(minLength: 0)
            ZStack {
                VoiceHalo(level: isFinishing ? 0 : controller.level, color: DSColor.avatar(look.color))
                AssistantAvatar(look: look, size: 96)
            }
            .frame(width: 280, height: 280)
            .accessibilityHidden(true)
            Text(verbatim: transcript.isEmpty ? L10n.string("voice.listening.short") : transcript)
                .font(DSFont.title3)
                .foregroundStyle(transcript.isEmpty ? DSColor.textSecondary : DSColor.textPrimary)
                .multilineTextAlignment(.center)
                .lineLimit(6)
                .truncationMode(.head)
                .padding(.horizontal, DSSpace.xl)
            Spacer(minLength: 0)
            controls
        }
        .padding(.bottom, DSSpace.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            DSColor.background.opacity(0.8)
                .background(.ultraThinMaterial)
                .ignoresSafeArea()
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { controller.cancelDictation() }
    }

    private var controls: some View {
        HStack(spacing: DSSpace.xxl) {
            control("xmark", fill: DSColor.surface, ink: DSColor.textPrimary) { controller.cancelDictation() }
                .accessibilityLabel(Text("voice.cancel"))
            control("checkmark", fill: DSColor.accent, ink: DSColor.onAccent) {
                controller.tapMicrophone(currentText: transcript)
            }
            .disabled(isFinishing)
            .accessibilityLabel(Text("voice.stop"))
        }
    }

    private func control(_ symbol: String, fill: Color, ink: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.title3.weight(.semibold))
                .foregroundStyle(ink)
                .frame(width: 60, height: 60)
                .background(Circle().fill(fill))
                .overlay(Circle().stroke(DSColor.separator, lineWidth: 1))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }
}

/// Soft shapes that turn slowly and swell with the voice. With "Reduce motion" they stay still.
struct VoiceHalo: View {
    /// 0 (silence) to 1 (loud).
    let level: Double
    let color: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if reduceMotion {
            HaloCanvas(time: 0, level: 0.35, color: color)
        } else {
            TimelineView(.animation) { timeline in
                HaloCanvas(
                    // The remainder keeps the angles small and precise; one jump an hour is not visible.
                    time: timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3_600),
                    level: level, color: color)
                    .animation(.easeOut(duration: 0.18), value: level)
            }
        }
    }
}

private struct HaloCanvas: View, Animatable {
    let time: Double
    var level: Double
    let color: Color

    /// The level glides between two measures of the microphone.
    var animatableData: Double {
        get { level }
        set { level = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            // At its largest (loud voice, highest wobble) the blurred shape still fits in the canvas.
            let base = Double(min(size.width, size.height)) / 2
            let radius = base * (0.5 + 0.22 * level)
            let wobble = 0.05 + 0.09 * level
            context.addFilter(.blur(radius: 10))
            let layers: [(color: Color, scale: Double, speed: Double, opacity: Double)] = [
                (DSColor.avatar(.lilac), 1.0, 0.7, 0.45),
                (DSColor.avatar(.apricot), 0.92, -0.9, 0.5),
                (color, 0.84, 1.2, 0.75)
            ]
            for (index, layer) in layers.enumerated() {
                let path = Self.blob(
                    center: center, radius: radius * layer.scale, wobble: wobble,
                    phase: time * layer.speed + Double(index) * 2.1)
                context.fill(path, with: .color(layer.color.opacity(layer.opacity)))
            }
        }
    }

    /// A closed, slightly irregular circle. The two waves have whole numbers of lobes, so the line closes exactly.
    private static func blob(center: CGPoint, radius: Double, wobble: Double, phase: Double) -> Path {
        let steps = 90
        var path = Path()
        for step in 0..<steps {
            let angle = Double(step) / Double(steps) * 2 * Double.pi
            let wave = sin(3 * angle + phase) + 0.6 * sin(2 * angle - 1.4 * phase)
            let distance = radius * (1 + wobble * wave)
            let x = Double(center.x) + distance * cos(angle)
            let y = Double(center.y) + distance * sin(angle)
            let point = CGPoint(x: x, y: y)
            if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }
}
