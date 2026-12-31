import Foundation
import TapeBridgeKit

/// A finished recording, as described to the person who made it.
struct SavedMovie: Equatable {
    enum Copy: Equatable { case none, inProgress, done(URL), failed }

    let url: URL
    let seconds: Double
    let bytes: Double
    let sound: String?
    /// Why it ended, unless they pressed Stop.
    let note: String?
    let endedEarly: Bool
    var copy = Copy.none
}

enum RecordingEnding {
    case stopped, tapeEnded, engine(EndReason)

    /// What to say about it, which is nothing if someone pressed Stop and all went well.
    static func explain(_ ending: RecordingEnding?, complete: Bool) -> (note: String?, endedEarly: Bool) {
        let safe = "Everything up to that point was saved."
        switch ending {
        case .stopped, .engine(.stopped): return complete ? (nil, false) : ("The recording stopped early. \(safe)", true)
        case .tapeEnded: return ("The tape ended, so recording stopped by itself. The blank ending was cut down to \(Int(StopRule.keptEndingSeconds)) seconds.", false)
        case .engine(.timeLimit): return ("Stopped at the length you chose.", false)
        case .engine(.diskFull): return ("Stopped because the disk was filling up. \(safe)", true)
        case .engine(.noPicture): return ("The video signal stopped. \(safe)", true)
        case .engine(.adapterLost): return ("The adapter was unplugged. \(safe)", true)
        case .engine(.encoderFailed), nil: return ("The recording stopped early. \(safe)", true)
        }
    }
}

extension EngineFailure {
    var explanation: String {
        switch self {
        case .adapterMissing: return "The adapter was unplugged."
        case .adapterBusy: return "Another app is using the adapter. Quit it and TapeBridge will connect by itself."
        case .adapterFailed: return "The adapter didn't respond. If this continues, unplug it and plug it back in."
        case .cannotRecord: return "A file couldn't be created in the folder you chose."
        case .notSaved: return "The movie couldn't be put together."
        case .unreadable: return "The movie couldn't be read."
        }
    }
}
