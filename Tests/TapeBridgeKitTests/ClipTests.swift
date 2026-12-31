import XCTest
@testable import TapeBridgeKit

final class ClipTests: XCTestCase {
    private let tape = ClipInfo(seconds: 60, width: 720, height: 480, pixelShape: .init(8, 9), rate: .init(60000, 1001))

    func testKnowsWhenThePictureCanBeCopied() {
        var edit = ClipEdit()
        XCTAssertFalse(edit.canKeepPicture(of: tape, fileExtension: "mp4"), "nothing to do yet")
        edit.delayMS = 40
        XCTAssertTrue(edit.canKeepPicture(of: tape, fileExtension: "MP4"))
        XCTAssertFalse(edit.canKeepPicture(of: tape, fileExtension: "avi"))
        edit.look.contrast = 1
        XCTAssertFalse(edit.canKeepPicture(of: tape, fileExtension: "mp4"))
        edit = ClipEdit()
        (edit.delayMS, edit.to) = (40, 30)
        XCTAssertFalse(edit.canKeepPicture(of: tape, fileExtension: "mp4"))
    }

    func testShapeAndEdges() {
        var edit = ClipEdit()
        XCTAssertEqual(edit.displayRatio(of: tape), 4.0 / 3, accuracy: 0.001)
        edit.shape = .wide
        XCTAssertEqual(edit.displayRatio(of: tape), 16.0 / 9, accuracy: 0.001)
        edit.trim = EdgeTrim(top: 60, bottom: 60)
        XCTAssertEqual(edit.displayRatio(of: tape), 16.0 / 9 * 480 / 360, accuracy: 0.001)
        XCTAssertEqual(edit.crop(of: tape), CropRect(x: 0, y: 60, width: 720, height: 360))
        let large = ClipInfo(seconds: 1, width: 1920, height: 1080)
        edit.trim = EdgeTrim(left: 240, right: 240)
        XCTAssertEqual(edit.crop(of: large)?.width, 1440, "larger pictures have larger edges")
    }

    func testDescribesAClip() {
        XCTAssertEqual(tape.summary, "720 × 480, 59.94 pictures a second")
        XCTAssertEqual(tape.pictureCount, 3596)
        XCTAssertEqual(ClipInfo.Fraction(1440, 1080), ClipInfo.Fraction(4, 3))
    }

    func testABlankEndingIsCutToSixSeconds() {
        XCTAssertEqual(StopRule.keptSeconds(recorded: 3900, idle: 300), 3606)
        XCTAssertEqual(StopRule.keptSeconds(recorded: 300, idle: 300), 6, "nothing ever played")
    }

    func testTimeInWords() {
        XCTAssertEqual([20, 70, 725, 3600, 5400, 20_000].map(roughDuration), ["less than a minute", "about a minute", "about 12 minutes", "about 60 minutes", "about 1½ hours", "about 5½ hours"])
    }
}

final class LookTests: XCTestCase {
    private typealias Colour = Look.Colour
    private func light(_ colour: Colour) -> Double { colour.x * 0.299 + colour.y * 0.587 + colour.z * 0.114 }

    func testNothingChangesUntilAsked() {
        for colour in [Colour(0, 0, 0), Colour(1, 1, 1), Colour(0.2, 0.5, 0.8)] {
            let result = Look().apply(to: colour)
            for i in 0..<3 { XCTAssertEqual(result[i], colour[i], accuracy: 1e-9) }
        }
        XCTAssertTrue(Look().isNeutral)
        XCTAssertFalse(Look(sharpness: 5).changesColours)
        XCTAssertFalse(Look(sharpness: 5).isNeutral)
    }

    func testEachControlDoesWhatItSays() {
        let grey = Colour(0.4, 0.4, 0.4), skin = Colour(0.7, 0.5, 0.4)
        XCTAssertGreaterThan(light(Look(brightness: 50).apply(to: grey)), 0.5)
        XCTAssertEqual(Look(brightness: 100).apply(to: Colour(1, 1, 1)).x, 1, accuracy: 1e-9)
        XCTAssertEqual(Look(brightness: 100).apply(to: Colour(0, 0, 0)).x, 0, accuracy: 1e-9)
        let warm = Look(warmth: 50).apply(to: grey)
        XCTAssertGreaterThan(warm.x, warm.z)
        XCTAssertEqual(light(warm), 0.4, accuracy: 0.001, "warmer, but not lighter")
        let plain = Look(colour: -100).apply(to: skin)
        XCTAssertEqual(plain.x, plain.z, accuracy: 1e-9)
        XCTAssertGreaterThan(Look(contrast: 60).apply(to: Colour(0.8, 0.8, 0.8)).x, 0.8)
        XCTAssertLessThan(Look(contrast: 60).apply(to: Colour(0.2, 0.2, 0.2)).x, 0.2)
        XCTAssertEqual(Look(blacks: 50).apply(to: Colour(0.1, 0.1, 0.1)).x, 0, accuracy: 0.001)
        XCTAssertEqual(Look(sharpness: 70).sharpeningGrid.reduce(0, +), 1, accuracy: 1e-9)
        for look in Look.presets.map(\.look) + [Look(brightness: -100, contrast: -100, shadows: 100, blacks: -100, colour: 100, warmth: -100, tint: 100, sharpness: 100)] {
            XCTAssertTrue(look.table().allSatisfy { $0.min() >= 0 && $0.max() <= 1 })
        }
    }

    func testCubeFileListsEveryColourWithRedFirst() {
        let lines = String(decoding: Look(contrast: 20).cubeFile(), as: UTF8.self).split(separator: "\n")
        XCTAssertEqual(lines.count, 2 + 33 * 33 * 33)
        XCTAssertEqual(lines[1], "LUT_3D_SIZE 33")
        let neutral = Look().table()
        XCTAssertEqual(neutral[1].x, 1.0 / 32, accuracy: 1e-9)
        XCTAssertEqual(neutral[33].y, 1.0 / 32, accuracy: 1e-9)
    }

    func testSuggestsGentleCorrections() {
        /// A made-up scene with greys of every level and some colour, all changed the same way.
        func scene(_ change: (Colour) -> Colour) -> [Colour] {
            (0..<2000).map { i in change(i % 4 == 0 ? Colour(0.7, 0.45, 0.35) : Colour(repeating: Double(i % 97) / 96)) }
        }
        let yellow = Look.suggested(for: scene { $0 * Colour(1, 0.95, 0.75) })
        XCTAssertLessThan(yellow.warmth, -5, "a yellow tape is made cooler")
        let faded = Look.suggested(for: scene { $0 * 0.5 + 0.18 })
        XCTAssertGreaterThan(faded.blacks, 20)
        XCTAssertGreaterThan(faded.contrast, 0)
        let dark = Look.suggested(for: scene { $0 * $0 * $0 })
        XCTAssertGreaterThan(dark.brightness, 5)
        let fine = Look.suggested(for: scene { $0 })
        XCTAssertLessThan(abs(fine.warmth) + abs(fine.tint) + abs(fine.brightness), 25)
        XCTAssertEqual(Look.suggested(for: []), Look())
    }
}
