import Foundation

/// The part of a picture that is kept.
public struct CropRect: Equatable {
    public let x: Int, y: Int, width: Int, height: Int

    public init(x: Int, y: Int, width: Int, height: Int) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    /// What this leaves out of a picture, such as "8 pixels left, 10 bottom (3% of the picture)".
    public func cutInWords(from size: (width: Int, height: Int)) -> String {
        let sides = [("left", x), ("right", size.width - x - width), ("top", y), ("bottom", size.height - y - height)].filter { $0.1 > 0 }
        guard !sides.isEmpty else { return "nothing" }
        let share = 100 * (1 - Double(width * height) / Double(size.width * size.height))
        let amounts = sides.enumerated().map { $0.offset == 0 ? "\($0.element.1) pixels \($0.element.0)" : "\($0.element.1) \($0.element.0)" }
        return "\(amounts.joined(separator: ", ")) (\(share < 1 ? "less than 1" : String(Int(share.rounded())))% of the picture)"
    }
}

/// How much to cut from each side of the picture, in its own pixels.
public struct EdgeTrim: Codable, Equatable {
    /// For a tape, which is 720 pixels wide.
    public static let limit = (horizontal: 160, vertical: 100)
    /// Blank strips up to this size belong to the player and adapter, not to what was filmed.
    static let strip = 24

    /// Larger pictures have more pixels to cut.
    public static func limit(width: Int) -> (horizontal: Int, vertical: Int) {
        let scale = PictureFrame.scale(width: width)
        return (min(limit.horizontal * scale, (width - 64) / 2), limit.vertical * scale)
    }

    public var top = 0, bottom = 0, left = 0, right = 0

    public init(top: Int = 0, bottom: Int = 0, left: Int = 0, right: Int = 0) {
        self.top = top
        self.bottom = bottom
        self.left = left
        self.right = right
    }

    var sides: [Int] { [top, bottom, left, right] }
    public var isOnlyStrips: Bool { sides.allSatisfy { $0 <= Self.strip } }

    /// At least this much from every side, and more where `other` asks for it.
    func atLeast(_ other: EdgeTrim) -> EdgeTrim {
        EdgeTrim(top: max(top, other.top), bottom: max(bottom, other.bottom), left: max(left, other.left), right: max(right, other.right))
    }

    /// What is left of the picture, or nil if nothing is cut. Encoders need even numbers.
    public func rect(width: Int = PictureFrame.tapeWidth, height: Int) -> CropRect? {
        let limit = Self.limit(width: width), tallest = max(0, (height - 64) / 2)
        func even(_ value: Int, _ limit: Int) -> Int { min(max(0, value) + 1, limit) & ~1 }
        let left = even(left, limit.horizontal), right = even(right, limit.horizontal)
        let top = even(top, min(limit.vertical, tallest)), bottom = even(bottom, min(limit.vertical, tallest))
        guard left + right + top + bottom > 0 else { return nil }
        return CropRect(x: left, y: top, width: width - left - right, height: height - top - bottom)
    }
}

/// Reports black edges once they have been there for several looks in a row. Something that was only
/// dark for a moment is never cut, and a picture that grows is believed at once.
public struct EdgeDetector {
    public static let looksNeeded = 6
    private var recent: [EdgeTrim] = []
    public var stable: EdgeTrim? {
        guard recent.count == Self.looksNeeded else { return nil }
        func least(_ side: KeyPath<EdgeTrim, Int>) -> Int { recent.map { $0[keyPath: side] }.min() ?? 0 }
        return EdgeTrim(top: least(\.top), bottom: least(\.bottom), left: least(\.left), right: least(\.right))
    }

    public init() {}

    public mutating func observe(_ frame: PictureFrame) {
        // A blank screen may mean another tape is next. Anything else too dark to judge says nothing.
        if frame.isBlank { recent = [] }
        guard let edges = frame.blackEdges else { return }
        recent = recent.suffix(Self.looksNeeded - 1) + [edges]
    }
}
