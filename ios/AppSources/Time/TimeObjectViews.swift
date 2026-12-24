import SwiftUI

/// The level of the sand for a given share of it, so that the volume (not the height) follows the time.
enum SandLevels {
    private static func soft(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let k = min(1, max(0, (x - a) / (b - a)))
        return k * k * (3 - 2 * k)
    }

    private static let volumes: [Double] = {
        var sums = [0.0]
        for index in 1...100 {
            let y = Double(index) / 100 - 0.005
            let radius = 0.008 + 0.57 * soft(0, 0.6, y) * (1 - 0.2 * soft(0.62, 1.04, y))
            sums.append(sums[index - 1] + radius * radius)
        }
        return sums
    }()

    /// Height (0 to 1) filled by a share of the volume of one bulb, counted from the neck.
    static func height(_ share: Double) -> Double {
        let wanted = min(1, max(0, share)) * volumes[100]
        var index = 0
        while index < 99 && volumes[index + 1] < wanted { index += 1 }
        let step = max(volumes[index + 1] - volumes[index], .leastNonzeroMagnitude)
        return min(1, (Double(index) + (wanted - volumes[index]) / step) / 100)
    }

    /// The two levels given to the shader for a tilt.
    static func levels(share: Double, roll: Double, pitch: Double) -> (top: Double, bottom: Double) {
        let upright = cos(roll) * cos(pitch)
        let weight = upright * upright
        let (above, below) = (share * 0.84, (1 - share) * 0.84)
        func side(_ part: Double) -> Double { (2 * part - 1) * 0.52 }
        func blend(_ a: Double, _ b: Double) -> Double { a * weight + b * (1 - weight) }
        return (
            blend(upright > 0 ? height(above) - 0.5 : 0.5 - height(1 - above), side(above)),
            blend(upright > 0 ? 0.5 - height(1 - below) : height(below) - 0.5, side(below))
        )
    }
}

/// The physics of the hourglass: a spring that brings it upright, lies it down in a pause and turns it over.
final class HourglassMotion {
    private(set) var roll = 0.0
    private(set) var pitch = 0.13
    /// Share of the sand still on top.
    private(set) var share: Double?
    private(set) var time = 0.0
    /// Added by the finger, in radians.
    var pull = 0.0
    var tip = 0.0
    private var speed = 0.0
    private var turns = 0.0
    private var last: Date?

    /// Turns it over: what was below is now above.
    func flip(forward: Bool) { turns += forward ? .pi : -.pi }

    func step(to date: Date, share wanted: Double, isLying: Bool, isStill: Bool) {
        let dt = min(0.05, max(0, date.timeIntervalSince(last ?? date)))
        last = date
        let rest = turns + (isLying ? .pi / 2 : 0) + pull
        if isStill {
            (roll, turns, speed, pitch) = (isLying ? .pi / 2 : 0, 0, 0, 0.13)
            share = wanted
            return
        }
        time += dt
        // Same spring as the mock-up, which ran at 60 steps a second.
        let beats = max(1, Int((dt * 60).rounded()))
        for _ in 0..<beats {
            speed += (rest - roll) * 0.045 - speed * 0.16
            roll += speed
            pitch += (0.13 + tip - pitch) * 0.12
        }
        if abs(turns) > 3, abs(roll - turns) < 0.6 {
            roll -= turns
            turns = 0
            share = 1 - (share ?? wanted)
        }
        guard turns == 0 else { return }
        let now = share ?? wanted
        share = now + (wanted - now) * (1 - exp(-dt * 3))
    }
}

struct HourglassView: View {
    /// Share of the time left, from 1 to 0.
    let share: Double
    var isPaused = false
    let motion: HourglassMotion
    var frameRate: Double = 30
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let tint = SpiritColors.parts(SpiritPalette.shared.colors.main)
        TimelineView(.animation(minimumInterval: 1 / frameRate, paused: reduceMotion)) { timeline in
            GeometryReader { space in
                Rectangle().fill(.white).colorEffect(shader(at: timeline.date, size: space.size, tint: tint))
            }
        }
        .accessibilityHidden(true)
    }

    private func shader(at date: Date, size: CGSize, tint: (Double, Double, Double)) -> Shader {
        motion.step(to: date, share: share, isLying: isPaused, isStill: reduceMotion)
        let sand = motion.share ?? share
        let levels = SandLevels.levels(share: sand, roll: motion.roll, pitch: motion.pitch)
        let runs = !isPaused && !reduceMotion && cos(motion.roll) * cos(motion.pitch) > 0.93 && sand > 0.001
        return ShaderLibrary.hourglass(
            .float2(size), .float(motion.roll), .float(motion.pitch),
            .float(motion.time.truncatingRemainder(dividingBy: 600)), .float(levels.top), .float(levels.bottom),
            .float(runs ? 1 : 0), .float(scheme == .dark ? 1 : 0), .float3(tint.0, tint.1, tint.2))
    }
}

/// The flame leans with the finger, goes out when it is blown, and lights itself again.
final class CandleMotion {
    private(set) var time = 0.0
    private(set) var bend = 0.0
    private(set) var flame = 1.0
    private(set) var smoke = 0.0
    private var speed = 0.0
    private var darkFor = 0.0
    private var isLit = true
    private var last: Date?

    /// `force` from the speed of the finger.
    func blow(_ force: Double) {
        speed += max(-9, min(9, force))
        if abs(force) > 7, isLit {
            isLit = false
            darkFor = 0
            smoke = 1
        }
    }

    func step(to date: Date, isStill: Bool) {
        let dt = min(0.05, max(0, date.timeIntervalSince(last ?? date)))
        last = date
        if isStill { (time, bend, flame, smoke) = (1.4, 0, 1, 0); return }
        time += dt
        speed += (-34 * bend - 3.6 * speed) * dt
        bend = max(-1.6, min(1.6, bend + speed * dt))
        if !isLit {
            darkFor += dt
            if darkFor > 2.6 { isLit = true }
        }
        flame += ((isLit ? 1 : 0) - flame) * (1 - exp(-dt * (isLit ? 3 : 14)))
        smoke = max(0, smoke - dt * 0.42)
    }
}

struct CandleView: View {
    let share: Double
    let motion: CandleMotion
    var frameRate: Double = 30
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let tint = SpiritColors.parts(SpiritPalette.shared.colors.main)
        TimelineView(.animation(minimumInterval: 1 / frameRate, paused: reduceMotion)) { timeline in
            GeometryReader { space in
                Rectangle().fill(.white).colorEffect(shader(at: timeline.date, size: space.size, tint: tint))
            }
        }
        .accessibilityHidden(true)
    }

    private func shader(at date: Date, size: CGSize, tint: (Double, Double, Double)) -> Shader {
        motion.step(to: date, isStill: reduceMotion)
        let time = motion.time
        let flicker = 0.93 + 0.045 * sin(9.1 * time) + 0.035 * sin(14.3 * time + 1)
        return ShaderLibrary.candle(
            .float2(size), .float(time.truncatingRemainder(dividingBy: 600)), .float(-0.8 + share), .float(motion.bend),
            .float(motion.flame * flicker), .float(motion.smoke), .float(scheme == .dark ? 1 : 0),
            .float3(tint.0, tint.1, tint.2))
    }
}
