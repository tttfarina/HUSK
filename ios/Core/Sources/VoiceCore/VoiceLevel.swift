import Foundation

/// Turns the loudness of the microphone into a smooth value between 0 (silence) and 1 (loud speech), for the animation
/// shown while listening. Only this number leaves the audio thread: no sound is kept.
public struct VoiceLevelMeter: Equatable, Sendable {
    /// Below: silence of a room. Above: someone speaking close to the phone.
    static let floorDecibels = -52.0
    static let ceilingDecibels = -18.0
    /// Rises fast (the animation answers the voice), falls slowly (it does not flicker between two words).
    static let attack = 0.6
    static let release = 0.25

    public private(set) var level = 0.0

    public init() {}

    /// Root mean square of the samples (0...1) as a 0...1 level.
    public static func normalized(rms: Float) -> Double {
        guard rms.isFinite, rms > 0 else { return 0 }
        let decibels = 20 * log10(Double(rms))
        let value = (decibels - floorDecibels) / (ceilingDecibels - floorDecibels)
        return min(max(value, 0), 1)
    }

    /// Adds a normalised value and returns the smoothed level.
    @discardableResult
    public mutating func add(_ value: Double) -> Double {
        let target = value.isFinite ? min(max(value, 0), 1) : 0
        level += (target - level) * (target > level ? Self.attack : Self.release)
        return level
    }
}
