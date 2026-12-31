import Foundation

/// One raw picture, as something to measure.
public struct PictureFrame {
    public static let tapeWidth = 720
    static let black = 28 // anything this dark counts as black bar

    public let bytes: Data
    public let width: Int, height: Int
    private let isTape: Bool

    /// A picture straight from a tape: 720 wide, YUYV, so every other byte is brightness.
    public init?(bytes: Data, height: Int) {
        guard bytes.count == Self.tapeWidth * height * 2 else { return nil }
        self.bytes = bytes
        width = Self.tapeWidth
        self.height = height
        isTape = true
    }

    /// A picture from a clip of any size: four bytes a pixel, blue first.
    public init?(bgra bytes: Data, width: Int, height: Int) {
        guard width >= 64, height >= 64, bytes.count == width * height * 4 else { return nil }
        self.bytes = bytes
        self.width = width
        self.height = height
        isTape = false
    }

    /// How many times wider than a tape, roughly.
    static func scale(width: Int) -> Int { max(1, width / tapeWidth) }

    /// From 16 for black to 235 for white, as tapes store it.
    private func luma(_ raw: UnsafeRawBufferPointer, _ x: Int, _ y: Int) -> UInt8 {
        if isTape { return raw[(y * width + x) * 2] }
        let i = (y * width + x) * 4
        let blue = Int(raw[i]) * 25, green = Int(raw[i + 1]) * 129, red = Int(raw[i + 2]) * 66
        let light = (blue + green + red + 128) >> 8
        return UInt8(16 + light)
    }

    /// Colours at a grid of points inside `area`, for judging a clip as a whole. Only for clips.
    public func colours(in area: CropRect?, step: Int = 12) -> [Look.Colour] {
        guard !isTape else { return [] }
        let area = area ?? CropRect(x: 0, y: 0, width: width, height: height)
        return bytes.withUnsafeBytes { raw in
            stride(from: area.y + step / 2, to: area.y + area.height, by: step).flatMap { y -> [Look.Colour] in
                stride(from: area.x + step / 2, to: area.x + area.width, by: step).map { x -> Look.Colour in
                    let i = (y * width + x) * 4
                    let colour = Look.Colour(Double(raw[i + 2]), Double(raw[i + 1]), Double(raw[i]))
                    return colour / 255
                }
            }
        }
    }

    /// Brightness at a grid of points, skipping the outer edge where tapes flicker.
    func brightness(stepX: Int, stepY: Int) -> [UInt8] {
        let rows = stride(from: height / 16, to: height * 15 / 16, by: stepY)
        let columns = stride(from: width / 18, to: width * 17 / 18, by: stepX)
        return bytes.withUnsafeBytes { raw -> [UInt8] in
            rows.flatMap { y -> [UInt8] in columns.map { x -> UInt8 in luma(raw, x, y) } }
        }
    }

    /// The flat blue, black or grey screen shown when no tape is playing. Tolerates a little on-screen text.
    public var isBlank: Bool {
        let sample = brightness(stepX: 8, stepY: 6)
        let middle = Int(sample.sorted()[sample.count / 2])
        return sample.filter { abs(Int($0) - middle) <= 6 }.count * 100 >= sample.count * 92
    }

    /// The black around the picture, or nil if the scene is too dark to tell black edges from a dark room.
    ///
    /// Thin strips count on any side. Anything larger must match on opposite sides, like the bars around a
    /// widescreen film, because darkness on one side only is usually part of the scene.
    public var blackEdges: EdgeTrim? {
        let scale = Self.scale(width: width), limit = EdgeTrim.limit(width: width), tallest = min(limit.vertical, height / 4)
        return bytes.withUnsafeBytes { raw -> EdgeTrim? in
            func luma(_ x: Int, _ y: Int) -> Int { Int(self.luma(raw, x, y)) }
            func mostlyBlack(_ values: [Int]) -> Bool { values.filter { $0 <= Self.black }.count * 100 >= values.count * 96 }
            func darkRow(_ y: Int) -> Bool { mostlyBlack(stride(from: width / 8, to: width * 7 / 8, by: 8).map { luma($0, y) }) }
            func darkColumn(_ x: Int) -> Bool { mostlyBlack(stride(from: height / 8, to: height * 7 / 8, by: 8).map { luma(x, $0) }) }
            func run(limit: Int, isDark: (Int) -> Bool) -> Int { (0..<limit).first { !isDark($0) } ?? limit }
            func judged(_ a: Int, _ b: Int, limit: Int, blur: Int) -> (Int, Int) {
                let areBars = min(a, b) >= 8 * scale && abs(a - b) <= 12 * scale && max(a, b) < limit
                func side(_ size: Int) -> Int { size == 0 || !(areBars || size <= (EdgeTrim.strip - 2) * scale) ? 0 : size + (size > 8 * scale ? 2 : blur) * scale }
                return (side(a), side(b))
            }
            let middle = stride(from: height / 4, to: height * 3 / 4, by: 12).flatMap { y -> [Int] in
                stride(from: width / 4, to: width * 3 / 4, by: 12).map { x -> Int in luma(x, y) }
            }
            guard middle.filter({ $0 > 45 }).count * 4 > middle.count else { return nil }
            // Blank lines end sharply, but the sides fade in over a pixel or two.
            let (top, bottom) = judged(run(limit: tallest, isDark: darkRow), run(limit: tallest) { darkRow(height - 1 - $0) }, limit: tallest, blur: 0)
            let (left, right) = judged(run(limit: width / 6, isDark: darkColumn),
                                       run(limit: width / 6) { darkColumn(width - 1 - $0) }, limit: width / 6, blur: 2)
            return EdgeTrim(top: top, bottom: bottom, left: left, right: right)
        }
    }
}
