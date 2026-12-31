import Foundation

/// What the engine found out about a finished movie.
public struct ClipInfo: Equatable {
    public struct Fraction: Equatable {
        public let top: Int, bottom: Int
        public var value: Double { Double(top) / Double(bottom) }

        public init(_ top: Int, _ bottom: Int) {
            func common(_ a: Int, _ b: Int) -> Int { b == 0 ? a : common(b, a % b) }
            let shared = max(1, common(top, bottom))
            self.top = top / shared
            self.bottom = bottom / shared
        }
        init?(_ text: Substring?) {
            let parts = (text ?? "").split(separator: "/").compactMap { Int($0) }
            guard parts.count == 2, parts[0] > 0, parts[1] > 0 else { return nil }
            self.init(parts[0], parts[1])
        }
    }

    public let seconds: Double
    public let width: Int, height: Int
    /// Width of one pixel divided by its height.
    public let pixelShape: Fraction
    /// Pictures per second, once interlaced ones are separated.
    public let rate: Fraction
    public let isInterlaced: Bool, isHDR: Bool
    public let pictureCodec: String
    /// Nil if there is no sound.
    public let soundCodec: String?

    public init(seconds: Double, width: Int, height: Int, pixelShape: Fraction = Fraction(1, 1), rate: Fraction = Fraction(30, 1),
                isInterlaced: Bool = false, isHDR: Bool = false, pictureCodec: String = "h264", soundCodec: String? = "aac") {
        self.seconds = seconds
        self.width = width
        self.height = height
        self.pixelShape = pixelShape
        self.rate = rate
        self.isInterlaced = isInterlaced
        self.isHDR = isHDR
        self.pictureCodec = pictureCodec
        self.soundCodec = soundCodec
    }

    public var pictureCount: Int { Int((seconds * rate.value).rounded()) }
    /// For example "720 × 480, 59.94 pictures a second".
    public var summary: String {
        let speed = rate.value.rounded() == rate.value ? String(Int(rate.value)) : String(format: "%.2f", rate.value)
        return "\(width) × \(height), \(speed) pictures a second" + (isInterlaced ? " (interlaced)" : "")
    }
}

/// How wide the picture should be shown, for clips that get it wrong.
public enum PictureShape: String, CaseIterable {
    case asIs, standard, wide

    public var title: String {
        switch self {
        case .asIs: return "As it is"
        case .standard: return "Standard 4:3"
        case .wide: return "Wide 16:9"
        }
    }

    /// The shape one pixel needs, or nil to leave it alone.
    public func pixelShape(for clip: ClipInfo) -> ClipInfo.Fraction? {
        switch self {
        case .asIs: return nil
        case .standard: return .init(4 * clip.height, 3 * clip.width)
        case .wide: return .init(16 * clip.height, 9 * clip.width)
        }
    }
}

/// Everything that can be changed about a finished movie, always into a new file.
public struct ClipEdit: Equatable {
    public enum Format: CaseIterable {
        case mp4, editing
        public var title: String { self == .mp4 ? "MP4, plays anywhere" : "MOV for editing (ProRes)" }
        public var fileExtension: String { self == .mp4 ? "mp4" : "mov" }
    }
    /// Two moments closer than this would leave nothing to watch.
    public static let shortest = 0.5
    public static let delayLimitMS = 500

    /// Nil keeps the start or end where it is.
    public var from: Double?, to: Double?
    public var trim = EdgeTrim()
    public var shape = PictureShape.asIs
    public var reducesPictureNoise = false
    public var look = Look()
    /// How many times wider and taller the new movie is.
    public var enlargement = 1
    public var sound = SoundTreatment.untouched
    /// Plays the sound later, or earlier if negative.
    public var delayMS = 0
    public var format = Format.mp4

    public init() {}

    public var changesSound: Bool { sound.mode != .original || delayMS != 0 }
    public var changesLength: Bool { from != nil || to != nil }
    public var changesPicture: Bool {
        trim != EdgeTrim() || shape != .asIs || reducesPictureNoise || !look.isNeutral || enlargement > 1
    }

    public func start() -> Double { from ?? 0 }
    public func end(of clip: ClipInfo) -> Double { to ?? clip.seconds }
    public func crop(of clip: ClipInfo) -> CropRect? { trim.rect(width: clip.width, height: clip.height) }

    /// Width divided by height, as it will look on screen.
    public func displayRatio(of clip: ClipInfo) -> Double {
        let pixel = (shape.pixelShape(for: clip) ?? clip.pixelShape).value
        let crop = crop(of: clip)
        return Double(crop?.width ?? clip.width) * pixel / Double(crop?.height ?? clip.height)
    }

    /// True if the picture can be copied as it is, without being encoded again.
    public func canKeepPicture(of clip: ClipInfo, fileExtension: String) -> Bool {
        !changesPicture && !changesLength && changesSound && !clip.isInterlaced && format == .mp4
            && ["mp4", "m4v"].contains(fileExtension.lowercased()) && ["h264", "hevc"].contains(clip.pictureCodec)
    }
}
