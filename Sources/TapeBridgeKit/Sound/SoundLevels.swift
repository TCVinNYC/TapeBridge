import Foundation

/// How loud each side is right now, in decibels, for a meter.
public struct SoundLevels: Equatable {
    public var left = -60.0, right = -60.0
    public init() {}
    /// From the loudest samples, where 1 is as loud as a file can hold.
    public init(peakLeft: Double, peakRight: Double) {
        func decibels(_ peak: Double) -> Double { max(-60, min(0, 20 * log10(max(peak, 0.000_01)))) }
        left = decibels(peakLeft)
        right = decibels(peakRight)
    }
}

/// Where the engine and the app draw the same lines.
enum SoundLimits {
    static let silentPeak = 60       // just above the noise of an adapter with nothing plugged in
    static let mostBoost = 24.0      // the most the engine will turn a tape up by itself
    static let peakCeiling = -2.0    // where the engine holds back loud moments
    static let clippingTolerance = 8 // a stray click isn't distortion
}
