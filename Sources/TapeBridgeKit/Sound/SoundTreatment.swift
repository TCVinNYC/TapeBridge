import Foundation

public enum SoundMode: String, Codable, CaseIterable {
    case automatic, even, manual, original

    public static let gainLimit = 24

    public var title: String {
        switch self {
        case .automatic: return "Automatic"
        case .even: return "Even out loud and quiet"
        case .manual: return "Set it myself"
        case .original: return "Don't change it"
        }
    }
    public var detail: String {
        switch self {
        case .automatic: return "Measures the whole recording and picks one volume that makes voices easy to hear. Sudden loud moments are held back so they don't distort."
        case .even: return "Brings quiet voices up and loud moments down. Background noise comes up too, and a long tape takes a few minutes longer to save."
        case .manual: return "One volume from start to end. Loud moments are held back so they can't distort."
        case .original: return "Saved exactly as captured, which is usually quiet."
        }
    }
}

/// Which of the tape's two sides are heard where. Every choice still makes a stereo file, so it plays in both ears.
public enum SoundChannels: String, Codable, CaseIterable {
    case automatic, stereo, mono, left, right, swapped

    public static let balanceLimit = 12

    public var title: String {
        switch self {
        case .automatic: return "Automatic"
        case .stereo: return "Stereo, as on the tape"
        case .mono: return "Mono, both sides mixed"
        case .left: return "Left side only"
        case .right: return "Right side only"
        case .swapped: return "Swap left and right"
        }
    }
    public var detail: String {
        switch self {
        case .automatic: return "Keeps real stereo. If one side is silent, weaker than it should be, or wired backwards, it is fixed."
        case .stereo: return "Left and right stay exactly as they are, even if one is silent."
        case .mono: return "The same sound in both ears. If voices turn dull, choose one side instead."
        case .left: return "The left side in both ears. For when the right has noise, or another language."
        case .right: return "The right side in both ears. For when the left has noise, or another language."
        case .swapped: return "For when the red and white plugs were the wrong way round."
        }
    }
    public var hasBalance: Bool { self == .stereo || self == .swapped }
}

/// What to do to a movie's sound.
public struct SoundTreatment: Equatable {
    public var mode = SoundMode.automatic
    /// Only used by `.manual`.
    public var gainDB = 0
    public var reducesNoise = false
    public var channels = SoundChannels.automatic
    /// Positive favours the right. Only used by channels that keep two different sides.
    public var balanceDB = 0

    public static let untouched = SoundTreatment(mode: .original)

    public init(mode: SoundMode = .automatic, gainDB: Int = 0, reducesNoise: Bool = false, channels: SoundChannels = .automatic, balanceDB: Int = 0) {
        self.mode = mode
        self.gainDB = gainDB
        self.reducesNoise = reducesNoise
        self.channels = channels
        self.balanceDB = balanceDB
    }

    public var summary: String {
        guard mode != .original else { return "Saved exactly as captured" }
        var parts = [mode == .manual ? "Your volume, \(decibels(gainDB))" : "\(mode.title) volume"]
        if mode == .even { parts = [mode.title] }
        if channels != .automatic { parts.append(channels.title.prefix(1).lowercased() + channels.title.dropFirst()) }
        if channels.hasBalance, balanceDB != 0 { parts.append("balance \(balanceInWords)") }
        if reducesNoise { parts.append("less hiss") }
        return parts.joined(separator: ", ")
    }
    public var balanceInWords: String { balanceDB == 0 ? "centre" : "\(balanceDB < 0 ? "left" : "right") +\(abs(balanceDB)) dB" }

    public enum OneSidedResult { case onBothSides, onOneSide, silent }
    /// What becomes of a tape with sound only on one side.
    public func result(onlySide: Int) -> OneSidedResult {
        if mode == .original || channels.hasBalance { return .onOneSide }
        return channels == (onlySide == 0 ? .right : .left) ? .silent : .onBothSides
    }

    /// What people will hear, given what automatic would do so far. Nil if the sound isn't touched.
    /// `usbtv-capture` decides the same way when it saves; see `sound_plan` in Engine/src/sound.c.
    public func plan(automaticGainDB: Double, sides: SoundSides) -> SoundPlan? {
        guard mode != .original else { return nil }
        let mix = SideMix(channels, balanceDB: balanceDB, sides: sides)
        if mode == .manual { return SoundPlan(gainDB: Double(gainDB), mix: mix) }
        let limit = Double(SoundMode.gainLimit), usual = SideMix(.automatic, sides: sides)
        return SoundPlan(gainDB: max(-limit, min(limit, automaticGainDB + usual.loudnessChange(sides) - mix.loudnessChange(sides))), mix: mix)
    }
}

public struct SoundPlan: Equatable {
    public let gainDB: Double, mix: SideMix
    public init(gainDB: Double, mix: SideMix) {
        self.gainDB = gainDB
        self.mix = mix
    }
}

/// How a tape's two sides compare.
public struct SoundSides: Equatable {
    /// 0 for left or 1 for right when the other side is dead.
    public let onlySide: Int?
    /// How much louder the left side is, in dB.
    public let differenceDB: Double
    /// 1 when both carry the same sound, 0 when they are unrelated, -1 when one is the other upside down.
    public let correlation: Double

    public init(onlySide: Int? = nil, differenceDB: Double = 0, correlation: Double = 0) {
        self.onlySide = onlySide
        self.differenceDB = differenceDB
        self.correlation = correlation
    }

    // Real stereo stays well inside these.
    public var isMono: Bool { onlySide == nil && correlation > 0.9 }
    public var isUpsideDown: Bool { onlySide == nil && correlation < -0.8 }
    var isUneven: Bool { (isMono || isUpsideDown) && abs(differenceDB) >= 2 }
}

/// How much of the tape's left and right goes into each side of the movie.
public struct SideMix: Equatable {
    public private(set) var left = SIMD2(1.0, 0.0), right = SIMD2(0.0, 1.0)

    public init(_ channels: SoundChannels, balanceDB: Int = 0, sides: SoundSides) {
        func even(_ difference: Double) -> (Double, Double) { // only ever turns a side down
            let less = pow(10, -abs(difference) / 20)
            return difference > 0 ? (less, 1) : (1, less)
        }
        let only: Int? = channels == .left ? 0 : channels == .right ? 1 : sides.onlySide
        let flip = sides.isUpsideDown ? -1.0 : 1.0
        if channels.hasBalance {
            let (l, r) = even(Double(balanceDB))
            (left, right) = channels == .swapped ? (SIMD2(0, l), SIMD2(r, 0)) : (SIMD2(l, 0), SIMD2(0, r))
        } else if let only {
            left = only == 0 ? SIMD2(1, 0) : SIMD2(0, 1)
            right = left
        } else if channels == .mono {
            left = SIMD2(0.5, 0.5 * flip)
            right = left
        } else {
            let (l, r) = sides.isMono || sides.isUpsideDown ? even(sides.differenceDB) : (1, 1)
            (left, right) = (SIMD2(l, 0), SIMD2(0, r * flip))
        }
    }

    /// How much louder the mix is than the tape's own two sides, in dB.
    func loudnessChange(_ sides: SoundSides) -> Double {
        let ratio = pow(10, sides.differenceDB / 10), l = ratio / (1 + ratio), r = 1 / (1 + ratio), shared = sides.correlation * (l * r).squareRoot()
        func energy(_ mix: SIMD2<Double>) -> Double {
            let own = mix.x * mix.x * l + mix.y * mix.y * r
            return own + 2 * mix.x * mix.y * shared
        }
        return 10 * log10(max(energy(left) + energy(right), 1e-6))
    }
}

/// "+5 dB", "−3 dB" or "0 dB".
public func decibels(_ change: Int) -> String { "\(change > 0 ? "+" : change < 0 ? "−" : "")\(abs(change)) dB" }
