import CryptoKit
import XCTest
@testable import TapeBridge
import TapeBridgeKit

/// Tiny made-up networks in both file formats, and what PyTorch made of a small picture with them.
/// scripts/assets/make-test-models.py made the files in Fixtures.
final class ModelTests: XCTestCase {
    private var folder: URL!
    override func setUp() { folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) }
    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private func fixture(_ name: String) throws -> URL { try XCTUnwrap(Bundle.module.url(forResource: "Fixtures/\(name)", withExtension: nil)) }
    private func wait(_ what: String, until isDone: () -> Bool, line: UInt = #line) {
        let end = Date() + 20
        while !isDone() && Date() < end { RunLoop.main.run(until: Date() + 0.02) }
        XCTAssertTrue(isDone(), "gave up waiting: \(what)", line: line)
    }

    private static let size = (width: 96, height: 64)
    private func picture(_ size: (width: Int, height: Int) = size) throws -> CVPixelBuffer {
        let picture = try PicturePool(width: size.width, height: size.height).take()
        picture.withBytes(readOnly: false) { start, row in
            for y in 0..<size.height { for x in 0..<size.width {
                let values = [x * y / 9, y * 3 + 40, x * 2 + y, 255].map { UInt8($0 % 256) }
                for i in 0..<4 { start.storeBytes(of: values[i], toByteOffset: y * row + x * 4 + i, as: UInt8.self) }
            } }
        }
        return picture
    }

    func testNetworksMatchPyTorch() throws {
        for name in ["tiny-compact.pth", "tiny-plksr.safetensors"] {
            let network = try Network(ModelWeights(contentsOf: fixture(name)))
            XCTAssertEqual(network.scale, 2)
            let model = try NetworkModel(network, width: Self.size.width, height: Self.size.height, enlargement: 2, keepsColours: false)
            let result = try XCTUnwrap(model.improve(picture()))
            XCTAssertEqual([result.size.width, result.size.height], [192, 128])
            let expected = try Data(contentsOf: fixture(name.components(separatedBy: ".")[0] + ".expected")).withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
            let bytes = result.tightBytes()
            var worst = 0, i = 0
            for y in stride(from: 0, to: 128, by: 7) { for x in stride(from: 0, to: 192, by: 5) { for colour in 0..<3 {
                worst = max(worst, abs(Int(bytes[(y * 192 + x) * 4 + 2 - colour]) - Int((max(0, min(1, expected[i])) * 255).rounded())))
                i += 1
            } } }
            XCTAssertEqual(i, expected.count)
            XCTAssertLessThanOrEqual(worst, 2, name)
        }
    }

    func testColoursAreKeptAndSizesCanBeReduced() throws {
        let network = try Network(ModelWeights(contentsOf: fixture("tiny-compact.pth"))), original = try picture()
        func average(_ picture: CVPixelBuffer) -> [Double] {
            let bytes = picture.tightBytes()
            return (0..<3).map { colour in Double(stride(from: colour, to: bytes.count, by: 4).reduce(0) { $0 + Int(bytes[$1]) }) / Double(bytes.count / 4) }
        }
        for enlargement in [1, 2] {
            let result = try XCTUnwrap(NetworkModel(network, width: 96, height: 64, enlargement: enlargement).improve(original))
            XCTAssertEqual(result.size.width, 96 * enlargement)
            for (new, old) in zip(average(result), average(original)) { XCTAssertEqual(new, old, accuracy: 6) }
        }
    }

    func testAppleModelsReturnOnePictureForEach() throws {
        guard AppleModels.isAvailable else { throw XCTSkip("Needs Apple silicon and macOS 26") }
        let model = try AppleModels.make(width: 706, height: 472)
        var count = 0
        func check(_ picture: CVPixelBuffer) {
            count += 1
            XCTAssertEqual([picture.size.width, picture.size.height], [1412, 944])
        }
        let picture = try picture((706, 472))
        for _ in 0..<5 { if let result = try model.add(picture) { check(result) } }
        while let result = try model.next() { check(result) }
        XCTAssertEqual(count, 5)
    }

    // MARK: Downloading, adding and deleting

    private func listing(_ file: URL, sha256: String? = nil) throws -> ModelListing {
        let data = try Data(contentsOf: file), page = URL(string: "https://example.com")!
        return ModelListing(id: "tiny", name: "Tiny", detail: "", author: "", licence: "", licencePage: page, page: page,
                            files: [.init(address: file, bytes: data.count, sha256: sha256 ?? SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined())], scale: 2)
    }

    func testDownloadsAreCheckedAndCanBeDeleted() throws {
        let store = ModelStore(folder: folder, catalogue: [try listing(fixture("tiny-compact.pth"))]), model = store.models[0]
        XCTAssertEqual(store.state(of: model), .absent)
        store.download(try XCTUnwrap(model.listing))
        wait("downloaded") { store.state(of: model) == .ready }
        XCTAssertEqual(try ModelStore.network(model, strength: 1).scale, 2)
        XCTAssertEqual(store.bytes(of: model), model.listing?.bytes)
        XCTAssertEqual(ModelStore(folder: folder, catalogue: store.models.compactMap(\.listing)).state(of: model), .ready, "still there next time")
        store.delete(model)
        XCTAssertEqual(store.state(of: model), .absent)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [], "nothing is left behind")
    }

    func testAChangedFileIsRefused() throws {
        let store = ModelStore(folder: folder, catalogue: [try listing(fixture("tiny-compact.pth"), sha256: String(repeating: "0", count: 64))]), model = store.models[0]
        store.download(try XCTUnwrap(model.listing))
        wait("refused") { if case .failed = store.state(of: model) { return true } else { return false } }
        XCTAssertEqual(store.bytes(of: model), 0)
    }

    func testAddingAFileOfYourOwn() throws {
        let store = ModelStore(folder: folder, catalogue: []), file = try fixture("tiny-plksr.safetensors")
        let model = try store.add(file)
        XCTAssertEqual([model.name], ["tiny-plksr"])
        XCTAssertEqual(model.scale, 2)
        XCTAssertThrowsError(try store.add(file), "nothing is replaced")
        XCTAssertThrowsError(try store.add(fixture("tiny-compact.expected")))
        store.delete(model)
        XCTAssertTrue(store.models.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path), "only the copy is deleted")
    }
}
