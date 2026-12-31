import Foundation
import TapeBridgeKit

/// Does to live sound roughly what the engine will do when saving: the same volume and channels, with loud moments held back.
struct LiveVolume {
    private static let ceiling: Float = 0.794 // -2 dB, as in the engine
    private static let glide: Float = 1 / 2_400 // 50 ms, so moving a slider doesn't click
    private static let release: Float = 1 / 3_840 // 80 ms
    private var targetLeft = SIMD2<Float>(1, 0), targetRight = SIMD2<Float>(0, 1)
    private var left = SIMD2<Float>(1, 0), right = SIMD2<Float>(0, 1)
    private var held: Float = 1, isTouched = false

    /// Nil when the sound is saved untouched.
    mutating func follow(_ plan: SoundPlan?) {
        isTouched = plan != nil
        let gain = Float(pow(10, (plan?.gainDB ?? 0) / 20))
        targetLeft = plan.map { SIMD2<Float>($0.mix.left) * gain } ?? SIMD2(1, 0)
        targetRight = plan.map { SIMD2<Float>($0.mix.right) * gain } ?? SIMD2(0, 1)
    }

    mutating func apply(_ tapeLeft: Float, _ tapeRight: Float) -> (Float, Float) {
        left += (targetLeft - left) * Self.glide
        right += (targetRight - right) * Self.glide
        let newLeft = left.x * tapeLeft + left.y * tapeRight, newRight = right.x * tapeLeft + right.y * tapeRight
        guard isTouched else { return (newLeft, newRight) }
        let needed = min(1, Self.ceiling / max(abs(newLeft), abs(newRight), 0.000_1))
        held = needed < held ? needed : held + (needed - held) * Self.release
        return (newLeft * held, newRight * held)
    }
}
