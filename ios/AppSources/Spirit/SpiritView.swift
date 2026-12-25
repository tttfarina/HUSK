import SwiftUI
import ProfileCore

/// The living spirit. It blinks, looks around, follows the finger and shows what is happening.
struct SpiritView: View {
    let look: SpiritLook
    var mood: SpiritMood = .calm
    var growth: Double = 1
    /// Kept by the owner to send passing feelings.
    var motion: SpiritMotion
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: reduceMotion)) { timeline in
            Canvas { context, size in
                motion.step(to: timeline.date, mood: mood, growth: growth, isStill: reduceMotion)
                SpiritPainter(look: look, time: motion.time, pose: motion.current, isMini: false)
                    .draw(in: context, size: size)
            }
        }
        .accessibilityHidden(true)
    }
}

/// The small spirit of the bar and of the lists of choices: body and eyes, almost still.
struct SpiritMark: View {
    let look: SpiritLook
    var isAlive = false
    var completedAt: Date? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 15, paused: reduceMotion || !isAlive)) { timeline in
            Canvas { context, size in
                let time = isAlive && !reduceMotion
                    ? timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600) * 0.8 : 1.4
                var pose = SpiritPose()
                if isAlive, !reduceMotion, let completedAt,
                   (0..<1.1).contains(timeline.date.timeIntervalSince(completedAt)) {
                    pose.feeling = SpiritFeeling(.joy)
                }
                SpiritPainter(look: look, time: time, pose: pose, isMini: true).draw(in: context, size: size)
            }
        }
        .accessibilityHidden(true)
    }
}
