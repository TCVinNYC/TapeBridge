import Foundation

/// The kind of file, which is also how its name ends.
public enum FileType: String, Codable, CaseIterable {
    case mp4, mov, mkv

    public var title: String { rawValue.uppercased() }
    public var detail: String {
        switch self {
        case .mp4: return "Plays anywhere."
        case .mov: return "For Macs and video editors."
        case .mkv: return "Holds every format, even lossless ones. Needs an app like VLC to play."
        }
    }
}

/// How picture and sound are stored inside the file. Raw values are the engine's own names.
public enum Codec: String, Codable, CaseIterable {
    case h264, h264Hardware = "h264-hw", hevcHardware = "hevc-hw", prores, ffv1

    public var title: String {
        switch self {
        case .h264: return "H.264"
        case .h264Hardware: return "H.264, faster (beta)"
        case .hevcHardware: return "HEVC, faster (beta)"
        case .prores: return "ProRes 422"
        case .ffv1: return "FFV1, lossless"
        }
    }
    /// Masters keep the tape's original interlaced picture, for editing or archiving.
    public var isMaster: Bool { self == .prores || self == .ffv1 }
    public var isHardware: Bool { self == .h264Hardware || self == .hevcHardware }
    /// The files it can be in, the most usual one first.
    public var fileTypes: [FileType] {
        switch self {
        case .prores: return [.mov, .mkv]
        case .ffv1: return [.mkv]
        default: return [.mp4, .mov, .mkv]
        }
    }
}

public enum OutputSize: String, Codable, CaseIterable {
    case native, square = "square-sd", hd720 = "720p", hd1080 = "1080p"

    public var title: String {
        switch self {
        case .native: return "Original"
        case .square: return "Original, square pixels"
        case .hd720: return "Enlarged to 720p"
        case .hd1080: return "Enlarged to 1080p"
        }
    }
}

public struct OutputFormat: Equatable {
    public var fileType = FileType.mp4
    public var codec = Codec.h264
    public var resolution = OutputSize.native
    public var smoothMotion = true
    public var useBitrate = false
    public var crf = 18
    public var videoKbps = 6000
    public var audioKbps = 192
    public var proresProfile = 2

    public init(codec: Codec = .h264, resolution: OutputSize = .native, smoothMotion: Bool = true, crf: Int = 18, audioKbps: Int = 192) {
        self.codec = codec
        fileType = codec.fileTypes[0]
        self.resolution = resolution
        self.smoothMotion = smoothMotion
        self.crf = crf
        self.audioKbps = audioKbps
    }

    /// Replaces combinations the engine would refuse with the nearest one it accepts.
    public var normalized: OutputFormat {
        var format = self
        if !codec.fileTypes.contains(fileType) { format.fileType = codec.fileTypes[0] }
        if codec.isMaster { format.resolution = .native }
        if codec.isHardware { format.useBitrate = true }
        return format
    }

    /// Chooses the kind of file, and if the codec doesn't fit in it, the closest one that does.
    public mutating func change(to type: FileType) {
        fileType = type
        if !codec.fileTypes.contains(type) { codec = type == .mov ? .prores : .h264 }
    }

    /// Picture and sound together, in megabits per second. Measured on clean and noisy footage.
    public var megabits: ClosedRange<Double> {
        let audio = Double(codec.isMaster ? 1536 : audioKbps) / 1000
        func range(_ low: Double, _ high: Double) -> ClosedRange<Double> { (low + audio)...(high + audio) }
        switch codec {
        case .ffv1: return range(60, 100)
        case .prores:
            let profiles: [Int: Double] = [1: 29, 2: 42, 3: 63] // LT, standard, HQ
            let video = profiles[proresProfile] ?? 42
            return range(video * 0.95, video * 1.05)
        case .h264 where !useBitrate:
            let quality = pow(2, Double(18 - crf) / 6) // six steps of CRF halve or double the size
            let sizes: [OutputSize: Double] = [.hd720: 2, .hd1080: 3.5]
            let size = sizes[resolution] ?? 1
            let scale = quality * size * (smoothMotion ? 1 : 0.6)
            return range(3 * scale, 10 * scale)
        default:
            let video = Double(videoKbps) / 1000
            return range(video * 0.8, video)
        }
    }
}

/// Like the other settings, one that is missing or no longer valid falls back to its default without losing the rest.
extension OutputFormat: Codable {
    private enum CodingKeys: String, CodingKey { case fileType, codec, resolution, smoothMotion, useBitrate, crf, videoKbps, audioKbps, proresProfile }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func read<Value: Decodable>(_ key: CodingKeys, into value: inout Value) {
            if let stored = try? values.decode(Value.self, forKey: key) { value = stored }
        }
        read(.codec, into: &codec)
        fileType = codec.fileTypes[0]
        read(.fileType, into: &fileType)
        read(.resolution, into: &resolution)
        read(.smoothMotion, into: &smoothMotion)
        read(.useBitrate, into: &useBitrate)
        read(.crf, into: &crf)
        read(.videoKbps, into: &videoKbps)
        read(.audioKbps, into: &audioKbps)
        read(.proresProfile, into: &proresProfile)
    }
}
