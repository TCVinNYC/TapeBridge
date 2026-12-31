import Foundation

/// How a whole movie sounds, and the volume change it was given or would be given.
public struct SoundReport: Equatable {
    public static let silentLUFS = -70.0

    public let gainDB: Double
    public let sides: SoundSides
    public let peakLeft: Int, peakRight: Int, clippedSamples: Int
    /// Loudness as people hear it. Speech is usually mixed to about -18.
    public let lufs: Double
    /// Where the loudest ten seconds begin.
    public let busiestSeconds: Double

    public init(gainDB: Double, sides: SoundSides = SoundSides(), peakLeft: Int, peakRight: Int, clippedSamples: Int, lufs: Double, busiestSeconds: Double) {
        self.gainDB = gainDB
        self.sides = sides
        self.peakLeft = peakLeft
        self.peakRight = peakRight
        self.clippedSamples = clippedSamples
        self.lufs = lufs
        self.busiestSeconds = busiestSeconds
    }

    public var isSilent: Bool { max(peakLeft, peakRight) < SoundLimits.silentPeak }

    public enum Loudness { case quiet, normal, loud }
    /// Within about 6 dB of speech at a normal volume, nobody reaches for the remote.
    public var loudness: Loudness { lufs < -24 ? .quiet : lufs > -13 ? .loud : .normal }

    /// True when automatic treatment would make a difference worth having.
    public var couldBeBetter: Bool { !isSilent && (loudness != .normal || sides.onlySide != nil || sides.isUpsideDown || sides.isUneven) }

    /// What a finished movie sounds like, and what can still be done about it.
    public var finding: String {
        var sentences: [String]
        switch loudness {
        case .quiet: sentences = ["This movie is quieter than most."]
        case .normal: sentences = ["This movie is at a normal volume."]
        case .loud: sentences = ["This movie is louder than most."]
        }
        if sides.onlySide != nil { sentences.append("Its sound is on one side only.") }
        else if sides.isUpsideDown { sentences.append("Its two sides cancel each other out, which makes voices hollow or faint.") }
        else if sides.isUneven { sentences.append("Both sides have the same sound, but the \(sides.differenceDB > 0 ? "left" : "right") one is louder.") }
        else if sides.isMono { sentences.append("It's mono: both sides have the same sound.") }
        if clippedSamples > SoundLimits.clippingTolerance {
            sentences.append("Some loud moments are distorted. That can't be repaired here; turn the player down, if it has a volume control, and record the tape again.")
        }
        return sentences.joined(separator: " ")
    }

    /// One line about a movie that was just saved with `treatment`.
    public func summary(after treatment: SoundTreatment) -> String {
        if isSilent { return "No sound on this recording" }
        if clippedSamples > SoundLimits.clippingTolerance { return "Some loud moments are distorted" }
        switch sides.onlySide.map(treatment.result) {
        case .onBothSides: return "Sound was on one side, now on both"
        case .onOneSide: return "Sound is on one side only"
        case .silent: return "Silent: the tape's sound is on the other side"
        case nil: break
        }
        let change = Int(gainDB.rounded())
        return change == 0 ? "Sound is clear, no distortion" : "Sound turned \(change > 0 ? "up" : "down") \(abs(change)) dB, no distortion"
    }
}
