/// What the person wants the recording for. Everything technical follows from this.
public enum RecordingGoal: String, Codable, CaseIterable, Identifiable {
    case watch, share, youtube, edit, archive, custom

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .watch: return "Watch and keep"
        case .share: return "Send to family"
        case .youtube: return "Upload to YouTube"
        case .edit: return "Edit it later"
        case .archive: return "Archive the original"
        case .custom: return "Custom"
        }
    }
    public var detail: String {
        switch self {
        case .watch: return "Looks like the tape. Plays on phones, TVs and computers."
        case .share: return "Smallest file, for messages and email links."
        case .youtube: return "Enlarged to 1080p so YouTube keeps the smooth motion."
        case .edit: return "ProRes, for Final Cut, Premiere or Resolve."
        case .archive: return "Original quality, for keeping. You choose the kind of file."
        case .custom: return "Choose the file, size and quality yourself."
        }
    }
    /// Goals whose own file may not play everywhere, so an MP4 beside it is useful.
    public var offersMP4Copy: Bool { self == .edit || self == .archive }
}
