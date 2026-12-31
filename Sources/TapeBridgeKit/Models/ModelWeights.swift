import Foundation

public enum ModelFileError: LocalizedError, Equatable {
    case notAModel, damaged, tooLarge, unsupported(String)

    public var errorDescription: String? {
        switch self {
        case .notAModel: return "This isn't a model file TapeBridge can read. Choose a .pth or .safetensors file."
        case .damaged: return "This model file is damaged. Download it again."
        case .tooLarge: return "This model file is too large to use here."
        case .unsupported(let why): return "TapeBridge can't use this model. \(why)"
        }
    }
}

/// The numbers that make up a neural network, by name.
///
/// Files come from the internet, so they are only ever read as data: a PyTorch file can hold a small program,
/// and this reader has no way to run one. Every length and position is checked before it is used.
public struct ModelWeights: Equatable {
    public struct Tensor: Equatable {
        public let shape: [Int], values: [Float]
        public init(shape: [Int], values: [Float]) {
            self.shape = shape
            self.values = values
        }
    }
    static let largestFile = 400_000_000

    public private(set) var tensors: [String: Tensor]

    public init(tensors: [String: Tensor]) { self.tensors = tensors }

    public init(contentsOf file: URL) throws {
        guard let bytes = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.size] as? Int else { throw ModelFileError.notAModel }
        guard bytes <= Self.largestFile else { throw ModelFileError.tooLarge }
        try self.init(data: Data(contentsOf: file, options: .mappedIfSafe))
    }

    public init(data: Data) throws {
        let bytes = Bytes(data)
        let found = bytes.starts(with: [0x50, 0x4B, 3, 4]) ? try PyTorchFile(bytes).tensors() : try SafetensorsFile(bytes).tensors()
        guard !found.isEmpty else { throw ModelFileError.notAModel }
        tensors = Self.withoutWrapping(found)
    }

    /// A mixture of two versions of one network: all of `self` at 0, all of `other` at 1.
    public func mixed(with other: ModelWeights, share: Double) throws -> ModelWeights {
        let share = Float(max(0, min(1, share)))
        guard Set(tensors.keys) == Set(other.tensors.keys) else { throw ModelFileError.damaged }
        return ModelWeights(tensors: try tensors.reduce(into: [:]) { result, item in
            guard let second = other.tensors[item.key], second.shape == item.value.shape else { throw ModelFileError.damaged }
            result[item.key] = Tensor(shape: second.shape, values: zip(item.value.values, second.values).map { $0 + ($1 - $0) * share })
        })
    }

    /// Training programs often store the network inside something else, along with an unfinished version.
    private static func withoutWrapping(_ all: [String: Tensor]) -> [String: Tensor] {
        var all = all
        for wrapper in ["params_ema.", "params.", "state_dict.", "model.", "module."] {
            let inside = all.filter { $0.key.hasPrefix(wrapper) }
            if !inside.isEmpty { all = Dictionary(uniqueKeysWithValues: inside.map { (String($0.key.dropFirst(wrapper.count)), $0.value) }) }
        }
        return all
    }
}

// MARK: - Reading safely

/// A file whose every access is checked.
private struct Bytes {
    private let data: Data
    let count: Int

    init(_ data: Data) {
        self.data = data
        count = data.count
    }

    func slice(_ start: Int, _ length: Int) throws -> Data {
        guard start >= 0, length >= 0, start <= count, length <= count - start else { throw ModelFileError.damaged }
        return data[data.startIndex + start ..< data.startIndex + start + length]
    }
    func part(_ start: Int, _ length: Int) throws -> Bytes { Bytes(try slice(start, length)) }
    func byte(_ at: Int) throws -> UInt8 { try slice(at, 1).first! }
    /// A whole number, smallest byte first.
    func number(_ at: Int, bytes: Int) throws -> Int {
        var value: UInt64 = 0
        for (i, byte) in try slice(at, bytes).enumerated() { value |= UInt64(byte) << (8 * UInt64(i)) }
        guard let result = Int(exactly: value) else { throw ModelFileError.damaged }
        return result
    }
    func text(_ at: Int, _ length: Int) throws -> String {
        guard let text = String(data: try slice(at, length), encoding: .utf8) else { throw ModelFileError.damaged }
        return text
    }
    func starts(with start: [UInt8]) -> Bool { count >= start.count && data.prefix(start.count).elementsEqual(start) }
}

private enum NumberKind {
    case half, single, double, brain

    var bytes: Int { self == .double ? 8 : self == .single ? 4 : 2 }

    func read(_ data: Data) -> [Float] {
        data.withUnsafeBytes { raw in
            (0..<raw.count / bytes).map { i in
                switch self {
                case .single: return Float(bitPattern: UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: i * 4, as: UInt32.self)))
                case .double: return Float(Double(bitPattern: UInt64(littleEndian: raw.loadUnaligned(fromByteOffset: i * 8, as: UInt64.self))))
                case .brain: return Float(bitPattern: UInt32(UInt16(littleEndian: raw.loadUnaligned(fromByteOffset: i * 2, as: UInt16.self))) << 16)
                case .half: return Self.float(half: UInt16(littleEndian: raw.loadUnaligned(fromByteOffset: i * 2, as: UInt16.self)))
                }
            }
        }
    }

    /// Swift has no half-precision numbers on Intel Macs.
    private static func float(half: UInt16) -> Float {
        let sign: Float = half >> 15 == 1 ? -1 : 1, exponent = Int(half >> 10 & 31), fraction = Float(half & 1023) / 1024
        if exponent == 31 { return fraction == 0 ? sign * .infinity : .nan }
        return exponent == 0 ? sign * fraction * 0x1p-14 : sign * (1 + fraction) * Float(sign: .plus, exponent: exponent - 15, significand: 1)
    }
}

/// How many numbers a shape holds, if that is sensible.
private func size(of shape: [Int]) throws -> Int {
    var size = 1
    for side in shape {
        guard side > 0, side <= 100_000 else { throw ModelFileError.damaged }
        size *= side
        guard size <= ModelWeights.largestFile / 2 else { throw ModelFileError.damaged }
    }
    return size
}

// MARK: - Safetensors: a JSON table of contents, then the numbers

private struct SafetensorsFile {
    let bytes: Bytes
    init(_ bytes: Bytes) { self.bytes = bytes }

    func tensors() throws -> [String: ModelWeights.Tensor] {
        struct Entry: Decodable { let dtype: String, shape: [Int], data_offsets: [Int] }
        guard bytes.count > 10, let length = try? bytes.number(0, bytes: 8), length < 50_000_000, length <= bytes.count - 8, try bytes.byte(8) == UInt8(ascii: "{") else { throw ModelFileError.notAModel }
        guard let contents = try JSONSerialization.jsonObject(with: Data(bytes.slice(8, length))) as? [String: Any] else { throw ModelFileError.damaged }
        let numbers = try bytes.part(8 + length, bytes.count - 8 - length)
        var tensors: [String: ModelWeights.Tensor] = [:]
        for (name, value) in contents where name != "__metadata__" {
            guard let entry = try? JSONDecoder().decode(Entry.self, from: JSONSerialization.data(withJSONObject: value)), entry.data_offsets.count == 2 else { throw ModelFileError.damaged }
            let kinds: [String: NumberKind] = ["F16": .half, "F32": .single, "F64": .double, "BF16": .brain]
            guard let kind = kinds[entry.dtype] else { continue } // counters and the like
            let count = try size(of: entry.shape)
            guard entry.data_offsets[1] - entry.data_offsets[0] == count * kind.bytes else { throw ModelFileError.damaged }
            tensors[name] = .init(shape: entry.shape, values: kind.read(try numbers.slice(entry.data_offsets[0], count * kind.bytes)))
        }
        return tensors
    }
}

// MARK: - PyTorch: a ZIP file with a list of instructions for building Python objects

private struct PyTorchFile {
    private let files: [String: Bytes], root: String

    init(_ bytes: Bytes) throws {
        files = try Self.unpack(bytes)
        guard let list = files.keys.first(where: { $0.hasSuffix("/data.pkl") || $0 == "data.pkl" }) else { throw ModelFileError.notAModel }
        root = String(list.dropLast("data.pkl".count))
    }

    /// PyTorch never compresses the parts, so neither does this.
    private static func unpack(_ bytes: Bytes) throws -> [String: Bytes] {
        // The table of contents is found from the end of the file.
        let last = max(0, bytes.count - 66_000)
        guard bytes.count >= 22, let end = stride(from: bytes.count - 22, through: last, by: -1).first(where: { (try? bytes.number($0, bytes: 4)) == 0x0605_4B50 }) else { throw ModelFileError.damaged }
        let count = try bytes.number(end + 10, bytes: 2)
        var at = try bytes.number(end + 16, bytes: 4), files: [String: Bytes] = [:]
        for _ in 0..<count {
            guard try bytes.number(at, bytes: 4) == 0x0201_4B50 else { throw ModelFileError.damaged }
            let method = try bytes.number(at + 10, bytes: 2), length = try bytes.number(at + 24, bytes: 4)
            let name = try bytes.number(at + 28, bytes: 2), extra = try bytes.number(at + 30, bytes: 2), comment = try bytes.number(at + 32, bytes: 2)
            let start = try bytes.number(at + 42, bytes: 4)
            guard method == 0 else { throw ModelFileError.unsupported("It is stored in an unusual way.") }
            let content = try start + 30 + bytes.number(start + 26, bytes: 2) + bytes.number(start + 28, bytes: 2)
            files[try bytes.text(at + 46, name)] = try bytes.part(content, length)
            at += 46 + name + extra + comment
        }
        return files
    }

    func tensors() throws -> [String: ModelWeights.Tensor] {
        guard let list = files[root + "data.pkl"] else { throw ModelFileError.damaged }
        var found: [String: ModelWeights.Tensor] = [:]
        var instructions = Instructions(list)
        try collect(instructions.follow(), name: "", depth: 0, into: &found)
        return found
    }

    private func collect(_ value: Value, name: String, depth: Int, into found: inout [String: ModelWeights.Tensor]) throws {
        guard depth < 6, found.count < 20_000 else { return }
        switch value {
        case .dictionary(let items):
            for (key, item) in items.pairs { try collect(item, name: name.isEmpty ? key : "\(name).\(key)", depth: depth + 1, into: &found) }
        case .tensor(let storage, let offset, let shape, let strides):
            let count = try size(of: shape)
            var step = 1
            for (side, stride) in zip(shape, strides).reversed() {
                guard side == 1 || stride == step else { throw ModelFileError.unsupported("Its numbers are in an unusual order.") }
                step *= side
            }
            guard let numbers = files["\(root)data/\(storage.key)"], offset >= 0, offset < ModelWeights.largestFile else { throw ModelFileError.damaged }
            found[name] = .init(shape: shape, values: storage.kind.read(try numbers.slice(offset * storage.kind.bytes, count * storage.kind.bytes)))
        default: break
        }
    }

    private final class Dictionary { var pairs: [(String, Value)] = [] }
    private struct Storage { let key: String, kind: NumberKind }
    private indirect enum Value {
        case nothing, mark, whole(Int), text(String), tuple([Value]), dictionary(Dictionary), name(String)
        case storage(Storage), tensor(Storage, offset: Int, shape: [Int], strides: [Int])

        var whole: Int? { if case .whole(let value) = self { return value } else { return nil } }
        var wholes: [Int]? {
            guard case .tuple(let values) = self else { return nil }
            let numbers = values.compactMap(\.whole)
            return numbers.count == values.count ? numbers : nil
        }
    }

    /// Follows the instructions of Python's "pickle" format as far as they describe tables of numbers. Where Python would
    /// call something by name, only three harmless names mean anything here, and everything else becomes `nothing`.
    private struct Instructions {
        private let bytes: Bytes
        private var at = 0, stack: [Value] = [], memory: [Int: Value] = [:]

        init(_ bytes: Bytes) { self.bytes = bytes }

        private mutating func number(_ length: Int) throws -> Int {
            defer { at += length }
            return try bytes.number(at, bytes: length)
        }
        private mutating func text(_ length: Int) throws -> String {
            defer { at += length }
            return try bytes.text(at, length)
        }
        private mutating func line() throws -> String {
            let start = at
            while try bytes.byte(at) != 10 { at += 1; guard at - start < 500 else { throw ModelFileError.damaged } }
            at += 1
            return try bytes.text(start, at - 1 - start)
        }
        private mutating func pop() throws -> Value {
            guard let value = stack.popLast() else { throw ModelFileError.damaged }
            return value
        }
        private mutating func popToMark() throws -> [Value] {
            guard let mark = stack.lastIndex(where: { if case .mark = $0 { return true } else { return false } }) else { throw ModelFileError.damaged }
            defer { stack.removeSubrange(mark...) }
            return Array(stack[(mark + 1)...])
        }
        private mutating func recall(_ index: Int) throws {
            guard let value = memory[index] else { throw ModelFileError.damaged }
            stack.append(value)
        }
        private func remember(_ values: [Value]) throws {
            guard case .dictionary(let items)? = stack.last else { return }
            guard values.count % 2 == 0 else { throw ModelFileError.damaged }
            for i in stride(from: 0, to: values.count, by: 2) { if case .text(let key) = values[i] { items.pairs.append((key, values[i + 1])) } }
        }

        mutating func follow() throws -> Value {
            while true {
                guard stack.count < 100_000 else { throw ModelFileError.damaged }
                let instruction = try bytes.byte(at)
                at += 1
                switch instruction {
                case 0x80: at += 1 // version
                case 0x95: at += 8 // length of what follows
                case UInt8(ascii: "."): return try pop()
                case UInt8(ascii: "("): stack.append(.mark)
                case UInt8(ascii: "}"): stack.append(.dictionary(Dictionary()))
                case UInt8(ascii: "]"), UInt8(ascii: ")"): stack.append(.tuple([]))
                case UInt8(ascii: "N"), 0x88: stack.append(.nothing)
                case 0x89: stack.append(.whole(0)) // false
                case UInt8(ascii: "K"): stack.append(.whole(try number(1)))
                case UInt8(ascii: "M"): stack.append(.whole(try number(2)))
                case UInt8(ascii: "J"): stack.append(.whole(Int(Int32(truncatingIfNeeded: try number(4)))))
                case 0x8A:
                    let length = try number(1)
                    guard length <= 7 else { throw ModelFileError.damaged }
                    stack.append(.whole(try number(length)))
                case UInt8(ascii: "G"): at += 8; stack.append(.nothing) // a fraction, such as a training setting
                case UInt8(ascii: "X"): stack.append(.text(try text(try number(4))))
                case 0x8C, UInt8(ascii: "U"): stack.append(.text(try text(try number(1))))
                case UInt8(ascii: "c"): stack.append(.name("\(try line()) \(try line())"))
                case 0x93:
                    guard case .text(let name) = try pop(), case .text(let module) = try pop() else { throw ModelFileError.damaged }
                    stack.append(.name("\(module) \(name)"))
                case UInt8(ascii: "q"): memory[try number(1)] = stack.last
                case UInt8(ascii: "r"): memory[try number(4)] = stack.last
                case 0x94: memory[memory.count] = stack.last
                case UInt8(ascii: "h"): try recall(try number(1))
                case UInt8(ascii: "j"): try recall(try number(4))
                case UInt8(ascii: "t"): stack.append(.tuple(try popToMark()))
                case 0x85, 0x86, 0x87:
                    let length = Int(instruction) - 0x84
                    guard stack.count >= length else { throw ModelFileError.damaged }
                    let values = Array(stack.suffix(length))
                    stack.removeLast(length)
                    stack.append(.tuple(values))
                case UInt8(ascii: "s"):
                    let value = try pop(), key = try pop()
                    try remember([key, value])
                case UInt8(ascii: "u"):
                    let pairs = try popToMark()
                    try remember(pairs)
                case UInt8(ascii: "a"), UInt8(ascii: "b"): _ = try pop() // adds to a list, or to an object's details
                case UInt8(ascii: "e"): _ = try popToMark()
                case UInt8(ascii: "Q"): stack.append(try storage(try pop()))
                case UInt8(ascii: "R"):
                    let details = try pop()
                    stack.append(try make(try pop(), details))
                default: throw ModelFileError.unsupported("It holds more than a network.")
                }
            }
        }

        private func storage(_ value: Value) throws -> Value {
            guard case .tuple(let parts) = value, parts.count >= 3, case .name(let type) = parts[1], case .text(let key) = parts[2] else { throw ModelFileError.damaged }
            let kinds: [String: NumberKind] = ["torch FloatStorage": .single, "torch HalfStorage": .half, "torch DoubleStorage": .double, "torch BFloat16Storage": .brain]
            guard let kind = kinds[type], !key.contains("/") else { return .nothing }
            return .storage(Storage(key: key, kind: kind))
        }

        private func make(_ callee: Value, _ details: Value) throws -> Value {
            guard case .name(let name) = callee, case .tuple(let parts) = details else { return .nothing }
            switch name {
            case "collections OrderedDict": return .dictionary(Dictionary())
            case "torch._utils _rebuild_parameter": return parts.first ?? .nothing
            case "torch._utils _rebuild_tensor_v2":
                guard parts.count >= 4, case .storage(let storage) = parts[0] else { return .nothing }
                guard let offset = parts[1].whole, let shape = parts[2].wholes, let strides = parts[3].wholes, shape.count == strides.count else { throw ModelFileError.damaged }
                return .tensor(storage, offset: offset, shape: shape, strides: strides)
            default: return .nothing
            }
        }
    }
}
