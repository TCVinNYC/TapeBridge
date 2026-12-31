import Foundation

/// The kinds of network TapeBridge can run. Both turn one picture into a larger one, and are common among
/// the free models people share.
public enum NetworkDesign: Equatable {
    /// "SRVGGNetCompact": a plain row of small steps. Fast.
    case compact(features: Int, layers: Int)
    /// "RealPLKSR": looks at a wide area around each point. Slow, with more natural results.
    case plksr(features: Int, blocks: [Int], last: Int, wideChannels: Int, wideKernel: Int, hasAttention: Bool)
}

/// A network that has been checked, so running it can't go wrong half way.
public struct Network: Equatable {
    /// How many times wider and taller its pictures come out.
    public let scale: Int
    public let design: NetworkDesign
    public let weights: ModelWeights

    public init(_ weights: ModelWeights) throws {
        self.weights = weights
        if weights.tensors["body.0.weight"] != nil { (design, scale) = try Self.compact(weights) }
        else if weights.tensors["feats.0.weight"] != nil { (design, scale) = try Self.plksr(weights) }
        else { throw ModelFileError.unsupported("It uses a different design. “Compact” (SRVGGNet) and “RealPLKSR” models work.") }
        guard weights.tensors.values.allSatisfy({ $0.values.allSatisfy(\.isFinite) }) else { throw ModelFileError.damaged }
    }

    public func mixed(with other: Network, share: Double) throws -> Network { try Network(weights.mixed(with: other.weights, share: share)) }

    /// Remembers which parts were expected, so that anything left over is noticed.
    private struct Checklist {
        let weights: ModelWeights
        var expected: Set<String> = []

        mutating func need(_ name: String, _ shape: [Int]) throws {
            guard weights.tensors[name]?.shape == shape else { throw ModelFileError.unsupported("Part of its network isn't what was expected.") }
            expected.insert(name)
        }
        mutating func step(_ name: String, from: Int, to: Int, kernel: Int) throws {
            try need("\(name).weight", [to, from, kernel, kernel])
            try need("\(name).bias", [to])
        }
        func finish() throws {
            guard Set(weights.tensors.keys) == expected else { throw ModelFileError.unsupported("Its network has parts that aren't supported yet.") }
        }
    }

    private static func scale(outputs: Int?) throws -> Int {
        guard let outputs, let scale = [1, 2, 3, 4].first(where: { 3 * $0 * $0 == outputs }) else { throw ModelFileError.unsupported("It doesn't make pictures in red, green and blue.") }
        return scale
    }
    private static func indices(_ weights: ModelWeights, after prefix: String) -> [Int] {
        Set(weights.tensors.keys.filter { $0.hasPrefix(prefix) }.compactMap { Int($0.dropFirst(prefix.count).prefix { $0 != "." }) }).sorted()
    }

    private static func compact(_ weights: ModelWeights) throws -> (NetworkDesign, Int) {
        let steps = indices(weights, after: "body."), features = weights.tensors["body.0.weight"]?.shape.first ?? 0
        guard let last = steps.last, steps == Array(0...last), last >= 2, last % 2 == 0, last <= 256, (1...512).contains(features) else { throw ModelFileError.damaged }
        let scale = try scale(outputs: weights.tensors["body.\(last).weight"]?.shape.first)
        var list = Checklist(weights: weights)
        for i in stride(from: 0, to: last, by: 2) {
            try list.step("body.\(i)", from: i == 0 ? 3 : features, to: features, kernel: 3)
            try list.need("body.\(i + 1).weight", [features])
        }
        try list.step("body.\(last)", from: features, to: 3 * scale * scale, kernel: 3)
        try list.finish()
        return (.compact(features: features, layers: last / 2), scale)
    }

    private static func plksr(_ weights: ModelWeights) throws -> (NetworkDesign, Int) {
        let steps = indices(weights, after: "feats."), blocks = steps.filter { weights.tensors["feats.\($0).refine.weight"] != nil }
        guard let last = steps.last, let first = blocks.first, blocks.count <= 128, !blocks.contains(last), let features = weights.tensors["feats.0.weight"]?.shape.first, features % 4 == 0, (8...512).contains(features),
              let wide = weights.tensors["feats.\(first).lk.conv.weight"]?.shape, wide.count == 4, wide[3] % 2 == 1, wide[3] <= 63, wide[0] < features else { throw ModelFileError.damaged }
        let scale = try scale(outputs: weights.tensors["feats.\(last).weight"]?.shape.first), hasAttention = weights.tensors["feats.\(first).attn.f.0.weight"] != nil
        var list = Checklist(weights: weights)
        try list.step("feats.0", from: 3, to: features, kernel: 3)
        for i in blocks {
            try list.step("feats.\(i).channel_mixer.0", from: features, to: features * 2, kernel: 3)
            try list.step("feats.\(i).channel_mixer.2", from: features * 2, to: features, kernel: 3)
            try list.step("feats.\(i).lk.conv", from: wide[0], to: wide[0], kernel: wide[3])
            if hasAttention { try list.step("feats.\(i).attn.f.0", from: features, to: features, kernel: 3) }
            try list.step("feats.\(i).refine", from: features, to: features, kernel: 1)
            try list.need("feats.\(i).norm.weight", [features])
            try list.need("feats.\(i).norm.bias", [features])
        }
        try list.step("feats.\(last)", from: features, to: 3 * scale * scale, kernel: 3)
        try list.finish()
        return (.plksr(features: features, blocks: blocks, last: last, wideChannels: wide[0], wideKernel: wide[3], hasAttention: hasAttention), scale)
    }
}
