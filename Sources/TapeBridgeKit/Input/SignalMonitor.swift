import Foundation

/// Turns a stream of measurements into the few things worth telling someone about their tape.
/// Time is passed in, so it can be tested without waiting.
public struct SignalMonitor {
    /// How long a condition must last before it is reported, so nothing flickers.
    private enum Patience { static let blank = 2.0, silent = 5.0, oneSided = 4.0, clipping = 5.0 }

    public struct Findings: Equatable {
        public internal(set) var isBlank = false
        public internal(set) var isSilent = false
        /// 0 for left or 1 for right when the other side is dead.
        public internal(set) var onlySide: Int?
        public var isOneSided: Bool { onlySide != nil }
        public internal(set) var isClipping = false
        public internal(set) var isVeryQuiet = false
        /// False until there has been any sound to judge.
        public internal(set) var hasHeardSound = false
        /// Share of the picture that never arrived, to a tenth of a percent.
        public internal(set) var lostPercent = 0.0
        public init() {}

        public var soundInWords: String {
            if isSilent { return "No sound" }
            if !hasHeardSound { return "Checking…" }
            if isClipping { return "Too loud, distorting" }
            if isOneSided { return "On one side only" }
            return isVeryQuiet ? "Very quiet" : "Sounds fine"
        }
    }

    public private(set) var findings = Findings()
    public private(set) var levels = SoundLevels()

    private var blankSince: Date?, motionlessSince: Date?
    private var quietSince: (left: Date?, right: Date?)
    private var clippedAt = Date.distantPast, clippedSamples = 0
    private var lastLook: [UInt8] = []

    public init() {}

    /// `savedGainDB` is the volume change the movie will get, so the meters show what will be saved.
    /// Nil means the sound is saved untouched.
    public mutating func observe(_ metrics: CaptureMetrics, savedGainDB: Double?, at now: Date) {
        let ceiling = savedGainDB == nil ? 0 : SoundLimits.peakCeiling
        func decibels(_ peak: Int) -> Double { max(-60, min(ceiling, 20 * log10(Double(max(peak, 1)) / 32768) + (savedGainDB ?? 0))) }
        levels.left = metrics.peakLeft < SoundLimits.silentPeak ? -60 : decibels(metrics.peakLeft)
        levels.right = metrics.peakRight < SoundLimits.silentPeak ? -60 : decibels(metrics.peakRight)

        quietSince.left = metrics.peakLeft < SoundLimits.silentPeak ? quietSince.left ?? now : nil
        quietSince.right = metrics.peakRight < SoundLimits.silentPeak ? quietSince.right ?? now : nil
        if silentSince == nil { findings.hasHeardSound = true }
        findings.isSilent = lasted(silentSince, Patience.silent, now)
        let isLeftDead = lasted(quietSince.left, Patience.oneSided, now), isRightDead = lasted(quietSince.right, Patience.oneSided, now)
        findings.onlySide = isLeftDead == isRightDead ? nil : isLeftDead ? 1 : 0
        findings.isVeryQuiet = metrics.gainDB >= SoundLimits.mostBoost

        if metrics.clippedSamples > clippedSamples + SoundLimits.clippingTolerance { clippedAt = now }
        clippedSamples = metrics.clippedSamples
        findings.isClipping = now.timeIntervalSince(clippedAt) < Patience.clipping

        let fields = Double(metrics.frames * 2 + metrics.incompleteFields)
        findings.lostPercent = fields > 0 ? (Double(metrics.incompleteFields) / fields * 1000).rounded() / 10 : 0
    }

    public mutating func observe(_ frame: PictureFrame, at now: Date) {
        let look = frame.brightness(stepX: 16, stepY: 12)
        let blank = frame.isBlank
        blankSince = blank ? blankSince ?? now : nil
        // A stopped camcorder shows a frozen screen of buttons, which isn't blank but isn't a tape either.
        motionlessSince = blank || Self.matches(look, lastLook) ? motionlessSince ?? now : nil
        lastLook = look
        findings.isBlank = lasted(blankSince, Patience.blank, now)
    }

    /// Seconds with no moving picture and no sound, both at once.
    public func idleSeconds(at now: Date) -> Double {
        guard let motionlessSince, let silentSince else { return 0 }
        return now.timeIntervalSince(max(motionlessSince, silentSince))
    }

    private var silentSince: Date? {
        guard let left = quietSince.left, let right = quietSince.right else { return nil }
        return max(left, right)
    }
    private func lasted(_ since: Date?, _ seconds: Double, _ now: Date) -> Bool {
        since.map { now.timeIntervalSince($0) >= seconds } ?? false
    }
    /// Analog noise moves every pixel a little; real movement moves some of them a lot.
    private static func matches(_ a: [UInt8], _ b: [UInt8]) -> Bool {
        guard a.count == b.count, !a.isEmpty else { return false }
        let moved = zip(a, b).filter { abs(Int($0) - Int($1)) > 14 }.count
        return moved * 100 < a.count
    }
}
