import Foundation

/// How big a recording is likely to be. A range, because noisy tapes make larger files.
public struct SizeEstimate: Equatable {
    public let low: Double, high: Double

    /// `learned` is the measured rate of an earlier recording, which beats any table.
    public init(megabits: ClosedRange<Double>, learned: Double?, seconds: Double) {
        let rate = learned.map { ($0 * 0.8)...($0 * 1.2) } ?? megabits
        low = rate.lowerBound * 125_000 * seconds
        high = rate.upperBound * 125_000 * seconds
    }

    private init(low: Double, high: Double) {
        self.low = low
        self.high = high
    }

    /// Two files made from one recording.
    public static func + (a: SizeEstimate, b: SizeEstimate) -> SizeEstimate { SizeEstimate(low: a.low + b.low, high: a.high + b.high) }

    public var text: String {
        let from = roundedSize(low), to = roundedSize(high)
        if from == to { return "about \(from)" }
        let sameUnit = from.suffix(2) == to.suffix(2)
        return "\(sameUnit ? String(from.dropLast(3)) : from)–\(to)"
    }

    /// Hours that fit on the disk. Finishing a movie briefly needs a second copy, so every hour counts twice.
    public func hoursOfRoom(freeBytes: Double, seconds: Double) -> Double {
        freeBytes / max(1, low + high) * seconds / 3600
    }
}

func roundedSize(_ bytes: Double) -> String {
    if bytes >= 10_000_000_000 { return String(format: "%.0f GB", bytes / 1_000_000_000) }
    if bytes >= 950_000_000 { return String(format: "%.1f GB", bytes / 1_000_000_000).replacingOccurrences(of: ".0 ", with: " ") }
    return String(format: "%.0f MB", max(10, (bytes / 10_000_000).rounded() * 10))
}

public func exactSize(_ bytes: Double) -> String {
    if bytes >= 1_000_000_000 { return String(format: "%.1f GB", bytes / 1_000_000_000) }
    return String(format: "%.0f MB", max(0, bytes) / 1_000_000)
}

public func clockTime(_ seconds: Double) -> String {
    let whole = seconds.isFinite ? max(0, Int(seconds)) : 0
    return String(format: "%02d:%02d:%02d", whole / 3600, whole / 60 % 60, whole % 60)
}

func durationInWords(minutes: Int) -> String {
    if minutes % 60 != 0 { return "\(minutes) minutes" }
    return minutes == 60 ? "1 hour" : "\(minutes / 60) hours"
}

/// "less than a minute", "about 12 minutes" or "about 3 hours".
public func roughDuration(_ seconds: Double) -> String {
    if seconds < 50 { return "less than a minute" }
    if seconds < 90 { return "about a minute" }
    if seconds < 85 * 60 { return "about \(Int((seconds / 60).rounded())) minutes" }
    let halves = Int((seconds / 1800).rounded())
    return halves == 2 ? "about an hour" : "about \(halves / 2)\(halves % 2 == 1 ? "½" : "") hours"
}
