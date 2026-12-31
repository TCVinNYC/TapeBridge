import Foundation

// The app's side of the events in docs/engine-protocol.md.

/// One line of the engine's standard output.
public enum EngineEvent: Equatable {
    case metrics(CaptureMetrics)
    case ended(EndReason)
    case sound(SoundReport)
    case saved(frames: Int)
    case failed(EngineFailure)
    case clip(ClipInfo)
    /// The size of the pictures about to arrive through a pipe.
    case pictures(width: Int, height: Int, rate: Double)
    /// How much of a new movie is finished.
    case progress(seconds: Double)

    /// Nil for lines this version doesn't know, which are safe to ignore.
    public init?(line: String) {
        let words = line.split(separator: " ")
        guard let name = words.first else { return nil }
        var fields: [Substring: Substring] = [:]
        for word in words.dropFirst() {
            let pair = word.split(separator: "=", maxSplits: 1)
            if pair.count == 2 { fields[pair[0]] = pair[1] }
        }
        func number(_ key: Substring) -> Double? { fields[key].flatMap { Double($0) }.flatMap { $0.isFinite ? $0 : nil } }
        func count(_ key: Substring) -> Int { max(0, Int(fields[key] ?? "") ?? 0) }
        switch name {
        case "METRICS":
            guard let elapsed = number("elapsed"), elapsed >= 0 else { return nil }
            self = .metrics(CaptureMetrics(elapsed: elapsed, frames: count("frames"), incompleteFields: count("incomplete"),
                                           usbErrors: count("errors"), peakLeft: count("peak_l"), peakRight: count("peak_r"),
                                           gainDB: number("gain_db") ?? 0, differenceDB: number("difference") ?? 0, correlation: number("correlation") ?? 0,
                                           clippedSamples: count("clipped"), videoBytes: count("video_bytes")))
        case "END": self = .ended(fields["reason"].flatMap { EndReason(rawValue: String($0)) } ?? .stopped)
        case "SOUND": self = .sound(SoundReport(gainDB: number("gain_db") ?? 0,
                                                sides: SoundSides(onlySide: number("only_side").flatMap { $0 >= 0 ? Int($0) : nil }, differenceDB: number("difference") ?? 0, correlation: number("correlation") ?? 0),
                                                peakLeft: count("peak_l"), peakRight: count("peak_r"), clippedSamples: count("clipped"),
                                                lufs: number("lufs") ?? SoundReport.silentLUFS, busiestSeconds: max(0, number("busiest") ?? 0)))
        case "SAVED": self = .saved(frames: count("frames"))
        case "CLIP":
            guard let seconds = number("seconds"), seconds > 0, count("width") > 0, count("height") > 0, let shape = ClipInfo.Fraction(fields["shape"]),
                  let rate = ClipInfo.Fraction(fields["rate"]) else { return nil }
            self = .clip(ClipInfo(seconds: seconds, width: count("width"), height: count("height"), pixelShape: shape, rate: rate, isInterlaced: fields["interlaced"] == "1",
                                  isHDR: fields["hdr"] == "1", pictureCodec: String(fields["picture"] ?? ""), soundCodec: fields["sound"].flatMap { $0 == "none" ? nil : String($0) }))
        case "PICTURES":
            guard count("width") > 0, count("height") > 0, let rate = ClipInfo.Fraction(fields["rate"]) else { return nil }
            self = .pictures(width: count("width"), height: count("height"), rate: rate.value)
        case "PROGRESS": self = .progress(seconds: max(0, number("seconds") ?? 0))
        case "ERROR": self = .failed(fields["code"].flatMap { EngineFailure(rawValue: String($0)) } ?? .adapterFailed)
        default: return nil
        }
    }
}

public enum EndReason: String {
    case stopped, timeLimit = "time_limit", noPicture = "no_picture", diskFull = "disk_full"
    case adapterLost = "adapter_lost", encoderFailed = "encoder_failed"
}

public enum EngineFailure: String {
    case adapterMissing = "adapter_missing", adapterBusy = "adapter_busy", adapterFailed = "adapter_failed"
    case cannotRecord = "cannot_record", notSaved = "not_saved", unreadable
}

public struct CaptureMetrics: Equatable {
    public let elapsed: Double
    public let frames: Int, incompleteFields: Int, usbErrors: Int
    /// Loudest sample since the last report, 0 to 32768, before `gainDB` is applied.
    public let peakLeft: Int, peakRight: Int
    /// The volume change automatic sound would make, judging by the tape so far.
    public let gainDB: Double
    /// How the two sides compare so far; see `SoundSides`.
    public let differenceDB: Double, correlation: Double
    public let clippedSamples: Int, videoBytes: Int

    public func seconds(pal: Bool) -> Double { Self.seconds(frames: frames, pal: pal) }
    public static func seconds(frames: Int, pal: Bool) -> Double { Double(frames) / (pal ? 25 : 30000 / 1001) }

    /// True when the signal is clearly the other TV system. NTSC sends 60 fields a second and PAL 50,
    /// whatever the adapter is set to; set to PAL, it never completes a picture from an NTSC source.
    public func looksLikeOtherSystem(pal: Bool) -> Bool {
        guard elapsed >= 2, usbErrors == 0 else { return false }
        let fieldRate = Double(frames * 2 + incompleteFields) / elapsed
        return pal ? frames == 0 && (55...65).contains(fieldRate) : (46...53.5).contains(fieldRate)
    }
}
