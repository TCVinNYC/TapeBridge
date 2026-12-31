import Foundation

/// When a recording ends, besides pressing Stop, which always works.
public enum StopRule: Hashable {
    case tapeEnds, manual, after(minutes: Int)

    /// How long the picture must be blank or frozen, and silent, before the tape counts as ended.
    public static let tapeEndMinutes = 5
    /// How much of the blank ending is kept, so a movie doesn't end in the middle of a breath.
    public static let keptEndingSeconds = 6.0
    public static let choices: [StopRule] = [.tapeEnds, .manual] + [30, 60, 90, 120, 180, 240, 360, 480].map { .after(minutes: $0) }

    /// How much of a recording to keep. `played` is how long it was when something last played. That can't be worked out from the time since
    /// then: pictures go missing when a tape runs out, so a recording grows more slowly than time passes, and the tape itself would be cut.
    public static func keptSeconds(played: Double) -> Double { played + keptEndingSeconds }

    public var title: String {
        switch self {
        case .tapeEnds: return "When the tape ends"
        case .manual: return "Only when I press Stop"
        case .after(let minutes): return "After \(durationInWords(minutes: minutes))"
        }
    }
    public var detail: String {
        let ending = "\(Self.tapeEndMinutes) minutes with no moving picture and no sound"
        switch self {
        case .tapeEnds: return "Stops by itself after \(ending), and cuts that blank ending down to \(Int(Self.keptEndingSeconds)) seconds. You can press Stop at any time."
        case .manual: return "Keeps recording, even a blank screen, until you press Stop or the disk is full."
        case .after: return "Stops sooner if the tape ends: \(ending). That blank ending is cut down to \(Int(Self.keptEndingSeconds)) seconds."
        }
    }
}
