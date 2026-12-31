import Foundation

public enum Framing: String, Codable, CaseIterable {
    case trimBars, hideEdges, manual, full

    public var title: String {
        switch self {
        case .trimBars: return "Automatic"
        case .hideEdges: return "Automatic, tighter"
        case .manual: return "Adjust by hand"
        case .full: return "Keep everything"
        }
    }
    public var detail: String {
        switch self {
        case .trimBars: return "Finds black bars and the thin black edges around the picture, and removes them."
        case .hideEdges: return "Also hides ragged sides and the flickering lines VHS tapes have at the bottom."
        case .manual: return "The preview shows the result as you change it."
        case .full: return "Nothing is cut off, black edges included."
        }
    }
}

public enum TVSystem: String, Codable { case automatic, ntsc, pal }



public struct RecordingSettings: Equatable {
    public var goal = RecordingGoal.watch
    public var custom = OutputFormat()
    public var svideo = false
    public var tvSystem = TVSystem.automatic
    /// The system in use. The app sets it when `tvSystem` is automatic.
    public var pal = false
    public var widescreen = false
    public var framing = Framing.trimBars
    /// Used when `framing` is manual.
    public var trim = EdgeTrim()
    public var reducesPictureNoise = false
    public var look = Look()
    public var sound = SoundTreatment()
    public var stop = StopRule.tapeEnds
    public var alsoMakeMP4 = true
    /// The kind of file for `RecordingGoal.archive`.
    public var archiveType = FileType.mkv
    /// Puts the edges, colours and so on into files that otherwise stay as the tape is.
    public var includesChanges = false
    public var nameStamp = NameStamp.none
    /// Empty means Movies/TapeBridge.
    public var folder = ""

    public init() {}

    public var format: OutputFormat { format(for: goal) }
    public func format(for goal: RecordingGoal) -> OutputFormat {
        switch goal {
        case .watch: return OutputFormat()
        case .share: return OutputFormat(resolution: .square, smoothMotion: false, crf: 23, audioKbps: 128)
        case .youtube: return OutputFormat(resolution: .hd1080, crf: 20, audioKbps: 256)
        case .edit: return OutputFormat(codec: .prores)
        case .archive: return Self.archive(archiveType)
        case .custom: return custom.normalized
        }
    }
    /// The best quality each kind of file can hold.
    private static func archive(_ type: FileType) -> OutputFormat {
        switch type {
        case .mp4: return OutputFormat(crf: 12, audioKbps: 320)
        case .mov: var format = OutputFormat(codec: .prores); format.proresProfile = 3; return format
        case .mkv: return OutputFormat(codec: .ffv1)
        }
    }

    public var frameHeight: Int { pal ? 576 : 480 }
    /// True for files meant to stay as the tape is, unless `includesChanges` says otherwise.
    public var canStayOriginal: Bool { goal == .archive || format.codec.isMaster }
    /// Whether the edges, colours and noise reduction go into the main file.
    public var changesFile: Bool { !canStayOriginal || includesChanges }
    /// Whether they go into any file at all.
    public var changesPicture: Bool { changesFile || makesMP4Copy }
    /// An archived original keeps its sound untouched. Its MP4 copy gets the chosen treatment.
    public var savedSound: SoundTreatment { goal == .archive && !includesChanges ? .untouched : sound }
    /// Whether the noise filter's work can be seen in any file.
    public var cleansPicture: Bool { changesPicture && reducesPictureNoise }
    /// What Listen and the meters should match: the movie people will actually play.
    public var heardSound: SoundTreatment { makesMP4Copy ? sound : savedSound }
    public var makesMP4Copy: Bool { makesMP4Copy(for: goal) }
    public func makesMP4Copy(for goal: RecordingGoal) -> Bool { offersMP4Copy(for: goal) && alsoMakeMP4 }
    public func offersMP4Copy(for goal: RecordingGoal) -> Bool { goal.offersMP4Copy && format(for: goal).fileType != .mp4 }
    /// Every file a goal produces, such as "MP4" or "MKV + MP4".
    public func fileTypes(for goal: RecordingGoal) -> String {
        format(for: goal).fileType.title + (makesMP4Copy(for: goal) ? " + MP4" : "")
    }

    /// The part of the picture to keep, or nil for all of it. An original that isn't changed ignores this; its MP4 copy doesn't.
    public func crop(blackEdges: EdgeTrim?) -> CropRect? {
        guard changesPicture else { return nil }
        let found = blackEdges ?? EdgeTrim()
        switch framing {
        case .full: return nil
        case .trimBars: return found.rect(height: frameHeight)
        case .hideEdges: return found.atLeast(EdgeTrim(bottom: 10, left: 8, right: 8)).rect(height: frameHeight)
        case .manual: return trim.rect(height: frameHeight)
        }
    }

    /// Width divided by height, as it should look on screen.
    public func displayRatio(crop: CropRect?) -> Double {
        let full = widescreen ? 16.0 / 9.0 : 4.0 / 3.0
        guard let crop else { return full }
        return full * (Double(crop.width) / 720) / (Double(crop.height) / Double(frameHeight))
    }
}

/// Reads settings saved by any version: anything missing or no longer valid falls back to its default,
/// so an update never discards the rest of someone's choices.
extension RecordingSettings: Codable {
    private enum Key: String, CodingKey {
        case goal, custom, svideo, tvSystem, pal, widescreen, framing, trim, reducesPictureNoise, look, alsoMakeMP4, archiveType, includesChanges, nameStamp, folder
        case sound, gainDB, reducesSoundNoise, soundChannels, balanceDB
        case lengthMinutes, blankStopMinutes
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        func read<Value: Decodable>(_ key: Key, into value: inout Value) {
            if let stored = try? values.decode(Value.self, forKey: key) { value = stored }
        }
        read(.goal, into: &goal)
        read(.custom, into: &custom)
        read(.svideo, into: &svideo)
        read(.tvSystem, into: &tvSystem)
        read(.pal, into: &pal)
        read(.widescreen, into: &widescreen)
        read(.framing, into: &framing)
        read(.trim, into: &trim)
        read(.reducesPictureNoise, into: &reducesPictureNoise)
        read(.look, into: &look)
        read(.sound, into: &sound.mode)
        read(.gainDB, into: &sound.gainDB)
        sound.gainDB = max(-SoundMode.gainLimit, min(SoundMode.gainLimit, sound.gainDB))
        read(.reducesSoundNoise, into: &sound.reducesNoise)
        read(.soundChannels, into: &sound.channels)
        read(.balanceDB, into: &sound.balanceDB)
        sound.balanceDB = max(-SoundChannels.balanceLimit, min(SoundChannels.balanceLimit, sound.balanceDB))
        read(.nameStamp, into: &nameStamp)
        read(.alsoMakeMP4, into: &alsoMakeMP4)
        read(.archiveType, into: &archiveType)
        read(.includesChanges, into: &includesChanges)
        read(.folder, into: &folder)
        var length = 0, blank = StopRule.tapeEndMinutes
        read(.lengthMinutes, into: &length)
        read(.blankStopMinutes, into: &blank)
        stop = length > 0 ? .after(minutes: length) : blank > 0 ? .tapeEnds : .manual
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: Key.self)
        try values.encode(goal, forKey: .goal)
        try values.encode(custom, forKey: .custom)
        try values.encode(svideo, forKey: .svideo)
        try values.encode(tvSystem, forKey: .tvSystem)
        try values.encode(pal, forKey: .pal)
        try values.encode(widescreen, forKey: .widescreen)
        try values.encode(framing, forKey: .framing)
        try values.encode(trim, forKey: .trim)
        try values.encode(reducesPictureNoise, forKey: .reducesPictureNoise)
        try values.encode(look, forKey: .look)
        try values.encode(sound.mode, forKey: .sound)
        try values.encode(sound.gainDB, forKey: .gainDB)
        try values.encode(sound.reducesNoise, forKey: .reducesSoundNoise)
        try values.encode(sound.channels, forKey: .soundChannels)
        try values.encode(sound.balanceDB, forKey: .balanceDB)
        try values.encode(nameStamp, forKey: .nameStamp)
        try values.encode(alsoMakeMP4, forKey: .alsoMakeMP4)
        try values.encode(archiveType, forKey: .archiveType)
        try values.encode(includesChanges, forKey: .includesChanges)
        try values.encode(folder, forKey: .folder)
        if case .after(let minutes) = stop { try values.encode(minutes, forKey: .lengthMinutes) }
        try values.encode(stop == .manual ? 0 : StopRule.tapeEndMinutes, forKey: .blankStopMinutes)
    }
}
