import XCTest
@testable import TapeBridgeKit

final class ModelWeightsTests: XCTestCase {
    private func safetensors(_ contents: String, numbers: [Float] = []) -> Data {
        var data = withUnsafeBytes(of: UInt64(contents.utf8.count).littleEndian) { Data($0) } + Data(contents.utf8)
        for number in numbers { withUnsafeBytes(of: number.bitPattern.littleEndian) { data.append(contentsOf: $0) } }
        return data
    }
    /// The smallest ZIP file that holds these, without compression.
    private func zip(_ files: [(String, Data)]) -> Data {
        func small(_ value: Int, _ bytes: Int) -> Data { Data((0..<bytes).map { UInt8(value >> (8 * $0) & 255) }) }
        var data = Data(), list = Data()
        for (name, content) in files {
            let start = data.count, sizes = small(content.count, 4) + small(content.count, 4) + small(name.utf8.count, 2) + small(0, 2)
            data += small(0x0403_4B50, 4) + small(20, 2) + small(0, 2) + small(0, 2) + small(0, 8) + sizes + Data(name.utf8) + content
            list += small(0x0201_4B50, 4) + small(20, 2) + small(20, 2) + small(0, 2) + small(0, 2) + small(0, 8) + sizes + small(0, 10) + small(start, 4) + Data(name.utf8)
        }
        return data + list + small(0x0605_4B50, 4) + small(0, 4) + small(files.count, 2) + small(files.count, 2) + small(list.count, 4) + small(data.count, 4) + small(0, 2)
    }

    func testReadsSafetensors() throws {
        let weights = try ModelWeights(data: safetensors(#"{"__metadata__":{"a":"b"},"params.x":{"dtype":"F32","shape":[2,1],"data_offsets":[0,8]}}"#, numbers: [1.5, -2]))
        XCTAssertEqual(weights.tensors, ["x": .init(shape: [2, 1], values: [1.5, -2])])
    }

    func testRefusesDamagedAndHostileFiles() {
        func problem(_ data: Data) -> ModelFileError? {
            do { _ = try ModelWeights(data: data); return nil } catch { return error as? ModelFileError }
        }
        XCTAssertEqual(problem(Data()), .notAModel)
        XCTAssertEqual(problem(Data("<!DOCTYPE html><title>Not found</title>".utf8)), .notAModel)
        XCTAssertEqual(problem(safetensors(#"{"x":{"dtype":"F32","shape":[2],"data_offsets":[0,8]}}"#)), .damaged, "numbers that aren't there")
        XCTAssertEqual(problem(safetensors(#"{"x":{"dtype":"F32","shape":[-2],"data_offsets":[0,-8]}}"#)), .damaged)
        XCTAssertEqual(problem(safetensors(#"{"x":{"dtype":"F32","shape":[99999,99999,99999,99999],"data_offsets":[0,8]}}"#)), .damaged, "too large to count")
        XCTAssertEqual(problem(Data([0x50, 0x4B, 3, 4]) + Data(count: 100)), .damaged)

        // Python would run a program for this one: os.system("...")
        let program = Data([0x80, 2]) + Data("cposix\nsystem\nX".utf8) + Data([4, 0, 0, 0]) + Data("true".utf8) + Data([0x85]) + Data("R.".utf8)
        XCTAssertEqual(problem(zip([("a/data.pkl", program)])), .notAModel, "a program is skipped, never run")
        XCTAssertEqual(problem(zip([("a/data.pkl", Data([0x80, 2, 0x52]))])), .damaged, "more taken than there is")
        XCTAssertEqual(problem(zip([("a/data.pkl", Data([0x80, 2, 0xFF]))])), .unsupported("It holds more than a network."))
        XCTAssertEqual(problem(zip([("a/readme.txt", Data())])), .notAModel)
    }

    func testMixesTwoVersions() throws {
        let one = ModelWeights(tensors: ["x": .init(shape: [2], values: [0, 10])]), two = ModelWeights(tensors: ["x": .init(shape: [2], values: [1, 20])])
        XCTAssertEqual(try one.mixed(with: two, share: 0.25).tensors["x"]?.values, [0.25, 12.5])
        XCTAssertThrowsError(try one.mixed(with: ModelWeights(tensors: ["y": .init(shape: [1], values: [1])]), share: 0.5))
    }

    func testOnlyRunsNetworksItKnows() throws {
        func tensor(_ shape: Int...) -> ModelWeights.Tensor { .init(shape: shape, values: Array(repeating: 0.1, count: shape.reduce(1, *))) }
        var parts = ["body.0.weight": tensor(4, 3, 3, 3), "body.0.bias": tensor(4), "body.1.weight": tensor(4), "body.2.weight": tensor(12, 4, 3, 3), "body.2.bias": tensor(12)]
        let network = try Network(ModelWeights(tensors: parts))
        XCTAssertEqual([network.scale], [2])
        XCTAssertEqual(network.design, .compact(features: 4, layers: 1))
        parts["body.1.weight"] = tensor(5)
        XCTAssertThrowsError(try Network(ModelWeights(tensors: parts)), "a wrong shape")
        parts["body.1.weight"] = tensor(4)
        parts["extra"] = tensor(1)
        XCTAssertThrowsError(try Network(ModelWeights(tensors: parts)), "a part nobody would use")
        XCTAssertThrowsError(try Network(ModelWeights(tensors: ["conv_first.weight": tensor(1)]))) { XCTAssertTrue($0.localizedDescription.contains("different design"), $0.localizedDescription) }
    }

    func testEveryListedModelIsComplete() {
        XCTAssertEqual(Set(ModelListing.all.map(\.id)).count, ModelListing.all.count)
        for file in ModelListing.all.flatMap(\.files) {
            XCTAssertEqual(file.address.scheme, "https")
            XCTAssertEqual(file.address.host, "github.com", "docs and the privacy statement promise this")
            XCTAssertEqual(file.sha256.count, 64)
        }
    }
}
