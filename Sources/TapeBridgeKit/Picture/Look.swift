import Foundation

/// How a picture's colours and sharpness are changed. Everything is 0 when nothing is.
///
/// The preview and the saved movie use the same table of colours, so they can't look different.
public struct Look: Codable, Equatable {
    public static let limit = 100

    public var brightness = 0, contrast = 0
    /// Lightens or darkens only the dark parts.
    public var shadows = 0
    /// Turns washed-out greys back into black, or the other way round.
    public var blacks = 0
    public var colour = 0
    /// Positive is warmer, towards orange.
    public var warmth = 0
    /// Positive is towards pink, negative towards green.
    public var tint = 0
    /// Never negative.
    public var sharpness = 0

    public init(brightness: Int = 0, contrast: Int = 0, shadows: Int = 0, blacks: Int = 0, colour: Int = 0, warmth: Int = 0, tint: Int = 0, sharpness: Int = 0) {
        self.brightness = brightness
        self.contrast = contrast
        self.shadows = shadows
        self.blacks = blacks
        self.colour = colour
        self.warmth = warmth
        self.tint = tint
        self.sharpness = sharpness
    }

    public var isNeutral: Bool { self == Look() }
    public var changesColours: Bool { self != Look(sharpness: sharpness) }

    /// Ready-made starting points.
    public static let presets: [(name: String, look: Look)] = [
        ("Livelier", Look(contrast: 30, blacks: 15, colour: 25, sharpness: 25)),
        ("Brighter", Look(brightness: 30, shadows: 25)),
        ("Warmer", Look(warmth: 30)),
        ("Cooler", Look(warmth: -30)),
        ("Black and white", Look(contrast: 20, colour: -100)),
    ]

    /// How much sharpening adds to each pixel, and takes from the average of its neighbours: rows of a 3 x 3 grid, which add up
    /// to 1. The engine does the same with whole numbers in Engine/src/look.c.
    public var sharpeningGrid: [Double] {
        let near = -Double(sharpness) / 600, corner = -Double(sharpness) / 1200
        return [corner, near, corner, near, 1 + Double(sharpness) / 100, near, corner, near, corner]
    }

    // MARK: What becomes of a colour

    public typealias Colour = SIMD3<Double> // red, green and blue from 0 to 1, as they are stored

    private static let lightWeights = Colour(0.299, 0.587, 0.114)
    private static func light(_ colour: Colour) -> Double { (colour * lightWeights).sum() }

    public func apply(to original: Colour) -> Colour {
        func share(_ value: Int) -> Double { Double(max(-Self.limit, min(Self.limit, value))) / Double(Self.limit) }
        var gains = Colour(1 + 0.2 * share(warmth), 1, 1 - 0.2 * share(warmth)) * Colour(1 + 0.06 * share(tint), 1 - 0.12 * share(tint), 1 + 0.06 * share(tint))
        gains /= Self.light(gains) // a change of colour shouldn't change how light it is
        var colour = original * gains

        let cut = 0.2 * abs(share(blacks))
        colour = blacks >= 0 ? (colour - cut) / (1 - cut) : colour * (1 - cut) + cut
        colour.clamp(lowerBound: Colour(repeating: 0), upperBound: Colour(repeating: 1))

        let curve = pow(2, -0.9 * share(brightness)), lift = share(shadows), stretch = share(contrast)
        for i in 0..<3 {
            var x = pow(colour[i], curve) // black and white stay where they are
            x += lift * x * pow(1 - x, 3)
            x += stretch >= 0 ? stretch * (x * x * (3 - 2 * x) - x) : -stretch * 0.5 * (0.5 - x)
            colour[i] = x
        }

        let grey = Colour(repeating: Self.light(colour))
        colour = grey + (colour - grey) * (1 + share(self.colour))
        return colour.clamped(lowerBound: Colour(repeating: 0), upperBound: Colour(repeating: 1))
    }

    // MARK: The table

    public static let tableSize = 33

    /// Every combination of 33 reds, 33 greens and 33 blues. Red changes fastest.
    public func table() -> [Colour] {
        let last = Double(Self.tableSize - 1)
        var colours: [Colour] = []
        colours.reserveCapacity(Self.tableSize * Self.tableSize * Self.tableSize)
        for b in 0..<Self.tableSize { for g in 0..<Self.tableSize { for r in 0..<Self.tableSize { colours.append(apply(to: Colour(Double(r), Double(g), Double(b)) / last)) } } }
        return colours
    }

    /// The same table as a .cube file, which most video editors can also open.
    public func cubeFile() -> Data {
        var text = "TITLE \"TapeBridge\"\nLUT_3D_SIZE \(Self.tableSize)\n"
        for colour in table() { text += "\(Float(colour.x)) \(Float(colour.y)) \(Float(colour.z))\n" }
        return Data(text.utf8)
    }

    // MARK: Choosing one automatically

    /// Suggests a look for pictures with these colours, which should come from several moments of a clip.
    /// Careful on purpose: it goes part of the way, because a snowy hill is meant to be white and a candle orange.
    public static func suggested(for colours: [Colour]) -> Look {
        guard colours.count > 100 else { return Look() }
        var look = Look()
        func percentile(_ share: Double, _ values: [Double]) -> Double { values[min(values.count - 1, Int(share * Double(values.count)))] }
        func limited(_ value: Double, _ limit: Double) -> Int { Int(max(-limit, min(limit, value)).rounded()) }

        // Only fairly grey, not too dark or bright colours say anything about the colour of the light.
        let greys = colours.filter { $0.max() - $0.min() < 0.18 && (0.2...0.9).contains(light($0)) }
        if greys.count * 12 > colours.count {
            let average = greys.reduce(Colour(repeating: 0), +) / Double(greys.count), level = light(average)
            let redToBlue = (average.x - average.z) / level, greenExcess = (average.y - (average.x + average.z) / 2) / level
            look.warmth = limited(-redToBlue * 0.6 / 0.4 * 100, 40)
            look.tint = limited(greenExcess * 0.6 / 0.18 * 100, 40)
        }

        let balanced = colours.map { light(look.apply(to: $0)) }.sorted()
        look.blacks = max(0, limited(percentile(0.01, balanced) * 0.8 / 0.2 * 100, 60))
        let lights = colours.map { light(look.apply(to: $0)) }.sorted()
        let middle = percentile(0.5, lights), top = percentile(0.99, lights)
        if middle > 0.03 { // half way towards an ordinary middle grey
            let wanted = pow(max(0.36, min(0.55, middle)) * middle, 0.5)
            look.brightness = limited(-log2(log(wanted) / log(middle)) / 0.9 * 100, 45)
        }
        if top - percentile(0.02, lights) < 0.8 { look.contrast = limited((0.8 - (top - percentile(0.02, lights))) * 100, 40) }
        look.colour = 10
        look.sharpness = 20
        return look
    }
}
