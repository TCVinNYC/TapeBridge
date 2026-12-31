import Foundation

// The app's side of the options in docs/engine-protocol.md.

/// A command line for the capture engine.
public struct EngineCommand: Equatable {
    public enum Source: Equatable { case adapter(key: String), simulated(scene: Int) }

    public let arguments: [String]
    /// Whoever runs the command writes this look's table to a file and adds `--look` with its path.
    public var colours: Look?

    init(arguments: [String], look: Look = Look()) {
        self.arguments = arguments + (look.sharpness > 0 ? ["--sharpen", String(look.sharpness)] : [])
        colours = look.changesColours ? look : nil
    }

    public static func preview(from source: Source, settings: RecordingSettings) -> EngineCommand {
        EngineCommand(arguments: ["--stall-seconds", "6", "--control"] + input(source, settings))
    }

    public static func record(to url: URL, from source: Source, settings: RecordingSettings, crop: CropRect?) -> EngineCommand {
        let format = settings.format
        var arguments = ["--record", url.path,
                         "--codec", format.codec.rawValue,
                         "--container", format.fileType.rawValue,
                         "--resolution", format.resolution.rawValue,
                         "--deinterlace", format.codec.isMaster ? "off" : format.smoothMotion ? "double" : "single",
                         "--rate-control", format.useBitrate ? "bitrate" : "quality",
                         "--crf", String(format.crf),
                         "--video-kbps", String(format.videoKbps),
                         "--audio-kbps", String(format.audioKbps),
                         "--prores-profile", String(format.proresProfile),
                         "--aspect", settings.widescreen ? "16:9" : "4:3"] + sound(settings.savedSound)
        if settings.changesFile { arguments += cropping(crop) + cleaning(settings) }
        if case .after(let minutes) = settings.stop { arguments += ["--seconds", String(minutes * 60)] }
        return EngineCommand(arguments: arguments + ["--control"] + input(source, settings), look: settings.changesFile ? settings.look : Look())
    }
    /// Said to a recording through its standard input: finish, and leave out everything after this many seconds.
    public static func stop(keeping seconds: Double) -> Data { Data("stop keep=\(String(format: "%.2f", seconds))\n".utf8) }
    /// Said to a preview or a recording: also show what noise reduction does. This never changes the recording.
    public static func previewNoise(_ on: Bool) -> Data { Data("noise-preview \(on ? "on" : "off")\n".utf8) }

    /// Makes an MP4 from a finished master, with every change the master doesn't have yet. `report` is the one from when the master was recorded.
    public static func copy(_ master: URL, to url: URL, settings: RecordingSettings, crop: CropRect?, report: SoundReport?) -> EngineCommand {
        let treatment = settings.savedSound == .untouched ? settings.sound : .untouched
        let picture = settings.changesFile ? [] : cropping(crop) + cleaning(settings)
        return EngineCommand(arguments: ["--copy-from", master.path, "--record", url.path] + sound(treatment) + levels(report) + picture,
                             look: settings.changesFile ? Look() : settings.look)
    }

    // MARK: Finished movies

    /// Answers with a `CLIP` event.
    public static func inspect(_ clip: URL) -> EngineCommand { EngineCommand(arguments: ["--inspect", clip.path]) }

    /// Listens to a finished movie and answers with a `SOUND` event.
    public static func measure(_ movie: URL) -> EngineCommand { EngineCommand(arguments: ["--measure", movie.path]) }

    /// The same picture with different sound, as a new file.
    public static func fixSound(of movie: URL, to url: URL, treatment: SoundTreatment, delayMS: Int = 0, report: SoundReport) -> EngineCommand {
        EngineCommand(arguments: ["--fix-sound", movie.path, "--record", url.path] + sound(treatment) + delay(delayMS) + levels(report))
    }

    /// Sends a clip's pictures from one moment on, through a pipe added with `--pictures`. Their colours are the clip's own.
    public static func pictures(of clip: URL, from start: Double, to end: Double? = nil, crop: CropRect? = nil, reducingNoise: Bool = false) -> EngineCommand {
        EngineCommand(arguments: ["--play", clip.path] + part(start, end) + cropping(crop) + (reducingNoise ? ["--clean-picture"] : []))
    }
    /// Sends a clip's sound from one moment on, through a pipe added with `--live-sound`. Without a `report`, `treatment` is ignored.
    public static func liveSound(of clip: URL, from start: Double, to end: Double? = nil, treatment: SoundTreatment = .untouched, delayMS: Int = 0, report: SoundReport? = nil) -> EngineCommand {
        EngineCommand(arguments: ["--play", clip.path] + part(start, end) + delay(delayMS) + sound(report == nil ? .untouched : treatment) + levels(report))
    }
    /// Makes a new movie. `report` is about the original's sound; nil if it has none.
    public static func render(_ clip: URL, info: ClipInfo, to url: URL, edit: ClipEdit, report: SoundReport?) -> EngineCommand {
        var arguments = ["--render", clip.path, "--record", url.path, "--codec", edit.format == .mp4 ? "h264" : "prores"] + part(edit.start(), edit.to) + cropping(edit.crop(of: info))
        if let shape = edit.shape.pixelShape(for: info) { arguments += ["--pixel-shape", "\(shape.top)/\(shape.bottom)"] }
        if edit.reducesPictureNoise { arguments.append("--clean-picture") }
        if edit.enlargement > 1 { arguments += ["--enlarge", String(edit.enlargement)] }
        arguments += sound(report == nil ? .untouched : edit.sound) + delay(edit.delayMS) + levels(report)
        return EngineCommand(arguments: arguments, look: edit.look)
    }

    public func adding(_ more: String...) -> EngineCommand {
        var command = EngineCommand(arguments: arguments + more)
        command.colours = colours
        return command
    }

    private static func part(_ start: Double, _ end: Double?) -> [String] {
        (start > 0 ? ["--from", String(format: "%.4f", start)] : []) + (end.map { ["--to", String(format: "%.4f", $0)] } ?? [])
    }
    private static func delay(_ ms: Int) -> [String] { ms == 0 ? [] : ["--sound-offset-ms", String(ms)] }
    private static func cropping(_ crop: CropRect?) -> [String] { crop.map { ["--crop", "\($0.x):\($0.y):\($0.width):\($0.height)"] } ?? [] }

    private static func cleaning(_ settings: RecordingSettings) -> [String] { settings.reducesPictureNoise ? ["--clean-picture"] : [] }

    private static func sound(_ treatment: SoundTreatment) -> [String] {
        var arguments = ["--sound", treatment.mode.rawValue]
        if treatment.mode == .manual { arguments += ["--gain-db", String(treatment.gainDB)] }
        guard treatment.mode != .original else { return arguments }
        if treatment.reducesNoise { arguments.append("--clean-sound") }
        arguments += ["--channels", treatment.channels.rawValue]
        if treatment.channels.hasBalance { arguments += ["--balance-db", String(-treatment.balanceDB)] }
        return arguments
    }
    private static func levels(_ report: SoundReport?) -> [String] {
        guard let report else { return [] } // the engine listens to the movie itself
        return ["--levels", "\(report.peakLeft):\(report.peakRight):\(report.lufs):\(report.sides.differenceDB):\(report.sides.correlation):\(report.busiestSeconds)"]
    }

    private static func input(_ source: Source, _ settings: RecordingSettings) -> [String] {
        var arguments: [String]
        switch source {
        case .adapter(let key): arguments = ["--device", key]
        case .simulated(let scene): arguments = ["--simulate", String(scene)]
        }
        if settings.pal { arguments.append("--pal") }
        if settings.svideo { arguments.append("--svideo") }
        return arguments
    }
}
