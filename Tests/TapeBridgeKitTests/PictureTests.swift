import XCTest
@testable import TapeBridgeKit

/// A picture whose brightness is given by a function of x and y.
func frame(_ luma: (Int, Int) -> UInt8) -> PictureFrame {
    var bytes = Data(repeating: 128, count: 720 * 480 * 2)
    for y in 0..<480 { for x in 0..<720 { bytes[(y * 720 + x) * 2] = luma(x, y) } }
    return PictureFrame(bytes: bytes, height: 480)!
}

/// Detailed enough not to be mistaken for a blank screen.
private func scene(_ x: Int, _ y: Int) -> UInt8 { (x / 24 + y / 24) % 2 == 0 ? 90 : 130 }

final class PictureTests: XCTestCase {
    func testSaysWhatIsCutOff() {
        XCTAssertEqual(CropRect(x: 8, y: 0, width: 704, height: 470).cutInWords(from: (720, 480)), "8 pixels left, 8 right, 10 bottom (4% of the picture)")
        XCTAssertEqual(CropRect(x: 0, y: 2, width: 720, height: 478).cutInWords(from: (720, 480)), "2 pixels top (less than 1% of the picture)")
    }

    private let letterboxed = frame { x, y in y < 60 || y >= 420 ? 16 : scene(x, y) }

    /// Measured on a real MiniDV tape through a USBTV007: 2 columns on the left, 8 on the right, 4 lines top and bottom.
    private let realTape = frame { x, y in x < 2 || x >= 712 || y < 4 || y >= 476 ? 16 : scene(x, y) }

    private func seen(_ frames: [PictureFrame]) -> EdgeTrim? {
        var detector = EdgeDetector()
        frames.forEach { detector.observe($0) }
        return detector.stable
    }

    func testEdgesAreReportedOnlyWhenSteady() {
        XCTAssertNil(seen(Array(repeating: letterboxed, count: 5)))
        XCTAssertEqual(seen(Array(repeating: letterboxed, count: 6)), EdgeTrim(top: 62, bottom: 62))
        XCTAssertNil(seen(Array(repeating: letterboxed, count: 6) + [frame { _, _ in 16 }]), "a blank screen may mean another tape")
        XCTAssertEqual(seen(Array(repeating: letterboxed, count: 6) + [frame(scene)]), EdgeTrim(), "a full picture is believed at once")
    }

    func testThinBlankEdgesOfARealTapeAreFound() {
        let edges = seen(Array(repeating: realTape, count: 6))
        XCTAssertEqual(edges, EdgeTrim(top: 4, bottom: 4, left: 4, right: 10))
        XCTAssertEqual(edges?.isOnlyStrips, true)
        XCTAssertEqual(edges?.rect(height: 480), CropRect(x: 4, y: 4, width: 706, height: 472))
    }

    func testDarknessInTheSceneIsNotAnEdge() {
        XCTAssertEqual(frame { x, y in y < 60 ? 16 : scene(x, y) }.blackEdges, EdgeTrim(), "dark on one side only")
        XCTAssertNil(frame { x, y in (x / 8 + y / 8) % 9 == 0 ? 60 : 16 }.blackEdges, "a dark room says nothing")
        XCTAssertEqual(seen(Array(repeating: realTape, count: 3) + [frame(scene)] + Array(repeating: realTape, count: 3)), EdgeTrim(), "it has to last")
    }

    func testTrimsNeverLeaveTooLittlePicture() {
        let most = EdgeTrim(top: 999, bottom: 999, left: 999, right: 999).rect(height: 480)
        XCTAssertEqual(most, CropRect(x: 160, y: 100, width: 400, height: 280))
        XCTAssertNil(EdgeTrim().rect(height: 480))
        XCTAssertEqual(EdgeTrim(left: 3).rect(height: 480), CropRect(x: 4, y: 0, width: 716, height: 480), "encoders need even numbers")
    }

    func testBlankScreens() {
        XCTAssertTrue(frame { _, _ in 41 }.isBlank)
        XCTAssertTrue(frame { x, y in (60..<200).contains(x) && (30..<60).contains(y) ? 235 : 41 }.isBlank, "a counter in the corner")
        XCTAssertFalse(frame { x, _ in UInt8(16 + x / 4) }.isBlank)
        XCTAssertNil(PictureFrame(bytes: Data(count: 10), height: 480))
    }
}
