import SwiftUI

/// What the spirit feels. Each one follows something that is really happening in the app.
enum SpiritMood: Hashable {
    case calm, listening, reading, thinking, proud, joy, surprise, sorry, tender, cuddle, asleep
}

/// A feeling is a set of numbers; the face glides from one to the next.
struct SpiritFeeling {
    var eyeOpen = 1.0
    var eyesClosed = 0.0
    var lids = 0.0
    var browAngle = 0.0
    var brows = 0.0
    var mouthOpen = 0.0
    var mouthWidth = 1.0
    var smile = 1.0
    var tilt = 0.0
    var squash = 0.0
    var energy = 0.0
    var cheeks = 0.25
    var lift = 0.0
    var glow = 1.0
    var hop = 0.0

    static let parts: [WritableKeyPath<SpiritFeeling, Double>] = [
        \.eyeOpen, \.eyesClosed, \.lids, \.browAngle, \.brows, \.mouthOpen, \.mouthWidth, \.smile, \.tilt, \.squash,
        \.energy, \.cheeks, \.lift, \.glow, \.hop
    ]

    mutating func glide(to target: SpiritFeeling, by share: Double) {
        for part in Self.parts { self[keyPath: part] += (target[keyPath: part] - self[keyPath: part]) * share }
    }

    init() {}

    init(_ mood: SpiritMood) {
        switch mood {
        case .calm: break
        case .listening:
            (eyeOpen, brows, browAngle, mouthWidth, smile) = (1.28, 1, -0.1, 0.6, 0.5)
            (tilt, lift, glow) = (0.11, 0.5, 1.15)
        case .reading:
            (eyeOpen, brows, browAngle, mouthWidth, smile, tilt, lift) = (0.95, 0.6, 0, 0.6, 0.3, 0.04, 0.1)
        case .thinking:
            (eyeOpen, brows, browAngle, mouthWidth, smile) = (0.9, 1.1, -0.12, 0.55, -0.25)
            (tilt, energy, lift, cheeks) = (-0.09, 1, 0.2, 0)
        case .proud:
            (eyeOpen, brows, browAngle, mouthWidth, smile) = (1.1, 1, -0.2, 1.25, 1.3)
            (tilt, lift, glow, cheeks) = (-0.06, 0.7, 1.2, 0.5)
        case .joy:
            (eyesClosed, mouthOpen, mouthWidth, smile) = (1, 0.8, 1.35, 1.2)
            (lift, glow, cheeks, hop, energy) = (1, 1.45, 1, 1, 0.35)
        case .surprise:
            (eyeOpen, brows, browAngle, mouthOpen, mouthWidth, smile) = (1.55, 1.7, -0.15, 0.75, 0.5, 0)
            (squash, lift, energy) = (0.09, 1, 0.6)
        case .sorry:
            (eyeOpen, lids, brows, browAngle, mouthWidth, smile) = (0.86, 0.35, 0.8, -0.75, 0.75, -0.9)
            (tilt, squash, lift, glow, cheeks) = (0.07, -0.08, -1, 0.6, 0.1)
        case .tender:
            (eyeOpen, lids, brows, browAngle, mouthWidth, smile) = (0.92, 0.25, 0.8, -0.4, 0.9, 1)
            (tilt, cheeks, glow, lift) = (0.09, 0.9, 1.1, -0.2)
        case .cuddle:
            (eyesClosed, mouthWidth, smile, tilt, squash) = (1, 1.1, 1.3, 0.13, -0.05)
            (cheeks, lift, glow) = (1.1, 0.3, 1.3)
        case .asleep:
            (eyeOpen, lids, mouthWidth, smile, mouthOpen) = (0.05, 1, 0.5, 0.4, 0.12)
            (tilt, squash, lift, glow, cheeks) = (0.12, -0.07, -0.8, 0.55, 0.3)
        }
    }
}

/// Everything the painter needs for one frame.
struct SpiritPose {
    var feeling = SpiritFeeling()
    var look = CGPoint.zero
    var blink = 0.0
    /// From 0 (a spark) to 1 (grown).
    var growth = 1.0
    var isCalm = false
}

/// The life of the spirit between two frames: where it looks, when it blinks, how it goes from one feeling to another.
final class SpiritMotion {
    private(set) var time = Double.random(in: 0...20)
    private(set) var pose = SpiritPose()
    private var last: Date?
    private var gaze = CGPoint.zero
    private var gazeLeft = 0.0
    private var nextBlink = 2.0
    private var wantedTilt = 0.0
    private var idleTilt = 0.0
    private var idle = 0.0
    private var flashes: [(mood: SpiritMood, left: Double)] = []

    init(growth: Double = 1) { pose.growth = growth }

    /// A feeling that passes ("content" after a yes).
    func flash(_ mood: SpiritMood, _ seconds: Double) {
        flashes.removeAll { $0.mood == mood }
        flashes.append((mood, seconds))
        idle = 0
    }

    /// Follows a finger. `point` goes from -1 to 1 on both axes.
    func look(at point: CGPoint) {
        gaze = CGPoint(x: min(1, max(-1, point.x)), y: min(1, max(-1, point.y)))
        gazeLeft = 1.8
        idle = 0
    }

    func wake() { idle = 0 }

    func step(to date: Date, mood wanted: SpiritMood, growth: Double, isStill: Bool) {
        let dt = min(0.05, max(0, date.timeIntervalSince(last ?? date)))
        last = date
        if isStill { time = 1.4 } else { time += dt }
        flashes = flashes.map { ($0.mood, $0.left - dt) }.filter { $0.left > 0 }
        idle = wanted == .calm && flashes.isEmpty ? idle + dt : 0
        let mood = flashes.last?.mood ?? (idle > 22 ? .asleep : wanted)
        let speed: Double = mood == .surprise ? 16 : mood == .asleep ? 1.6 : 8
        pose.feeling.glide(to: SpiritFeeling(mood), by: isStill ? 1 : 1 - exp(-dt * speed))
        pose.isCalm = mood == .calm
        turnEyes(mood, dt)
        let share = isStill ? 1 : 1 - exp(-dt * 6)
        pose.look.x += (gaze.x - pose.look.x) * share
        pose.look.y += (gaze.y - pose.look.y) * share
        pose.growth += (growth - pose.growth) * (isStill ? 1 : 1 - exp(-dt * 2.6))
        idleTilt += (wantedTilt - idleTilt) * share * 0.4
        nextBlink -= dt
        pose.blink = nextBlink < 0.16 && !isStill ? sin(max(0, nextBlink) / 0.16 * .pi) : 0
        if nextBlink < 0 { nextBlink = Double.random(in: 0...1) < 0.2 ? 0.3 : Double.random(in: 2...5.4) }
    }

    /// The pose to draw now, with the small movements added on top.
    var current: SpiritPose {
        var shown = pose
        if pose.isCalm { shown.feeling.tilt += idleTilt }
        return shown
    }

    private func turnEyes(_ mood: SpiritMood, _ dt: Double) {
        gazeLeft -= dt
        switch mood {
        case .thinking: gaze = CGPoint(x: sin(time * 1.3) * 0.5 + 0.35, y: -0.9)
        case .reading: gaze = CGPoint(x: sin(time * 3) * 0.55, y: 0.9)
        case .proud: gaze = CGPoint(x: 0.1, y: -0.8)
        case .sorry: gaze = CGPoint(x: -0.35, y: 0.6)
        case .asleep: gaze = CGPoint(x: 0, y: 0.5)
        case .tender: gaze = CGPoint(x: 0, y: 0.1)
        default:
            if gazeLeft < -2.6 {
                gazeLeft = -0.01
                gaze = CGPoint(x: Double.random(in: -0.9...0.9), y: Double.random(in: -0.7...0.2))
                wantedTilt = Double.random(in: -0.07...0.07)
            }
        }
    }
}
