import XCTest
@testable import TapeBridgeKit

final class SoundTests: XCTestCase {
    private let stereo = SoundSides(differenceDB: 6.02, correlation: 0.3), oneSide = SoundSides(onlySide: 0, differenceDB: 60)
    private let unevenMono = SoundSides(differenceDB: 6.02, correlation: 0.99), upsideDown = SoundSides(correlation: -0.95)

    /// The same cases, with the same answers, as test_channels in Engine/tests/engine_tests.c: what people hear
    /// while recording has to be what gets saved.
    func testChannelsMatchTheEngine() throws {
        func check(_ channels: SoundChannels, balance: Int = 0, _ sides: SoundSides, lufs: Double, _ left: Double, _ right: Double, _ gain: Double, line: UInt = #line) throws {
            let automatic = -18 - lufs - SideMix(.automatic, sides: sides).loudnessChange(sides) // what the engine reports while recording
            let plan = try XCTUnwrap(SoundTreatment(channels: channels, balanceDB: balance).plan(automaticGainDB: automatic, sides: sides))
            XCTAssertEqual(plan.mix.left.x * 0.8 + plan.mix.left.y * 0.4, left, accuracy: 0.001, line: line)
            XCTAssertEqual(plan.mix.right.x * 0.8 + plan.mix.right.y * 0.4, right, accuracy: 0.001, line: line)
            XCTAssertEqual(plan.gainDB, gain, accuracy: 0.02, line: line)
        }
        try check(.automatic, stereo, lufs: -20, 0.8, 0.4, 2)
        try check(.automatic, oneSide, lufs: -23, 0.8, 0.8, 1.99)
        try check(.automatic, unevenMono, lufs: -20, 0.4, 0.4, 5.97)
        try check(.automatic, upsideDown, lufs: -20, 0.8, -0.4, 2)
        try check(.stereo, oneSide, lufs: -23, 0.8, 0.4, 5)
        try check(.stereo, balance: 6, stereo, lufs: -20, 0.401, 0.4, 5.97)
        try check(.swapped, balance: -6, stereo, lufs: -20, 0.4, 0.401, 5.97)
        try check(.left, stereo, lufs: -20, 0.8, 0.8, -0.04)
        try check(.right, stereo, lufs: -20, 0.4, 0.4, 5.98)
        try check(.mono, unevenMono, lufs: -20, 0.6, 0.6, 2.47)
        try check(.mono, oneSide, lufs: -23, 0.8, 0.8, 1.99)
        try check(.mono, upsideDown, lufs: -20, 0.2, 0.2, 2.11)
        XCTAssertNil(SoundTreatment.untouched.plan(automaticGainDB: 5, sides: stereo))
        XCTAssertEqual(SoundTreatment(mode: .manual, gainDB: -3, channels: .mono).plan(automaticGainDB: 9, sides: stereo)?.gainDB, -3)
    }

    func testChoicesThatWouldLoseTheSoundAreCaught() {
        XCTAssertEqual(SoundChannels.allCases.map { SoundTreatment(channels: $0).result(onlySide: 0) },
                       [.onBothSides, .onOneSide, .onBothSides, .onBothSides, .silent, .onOneSide])
        XCTAssertEqual(SoundTreatment(channels: .left).result(onlySide: 1), .silent)
        XCTAssertEqual(SoundTreatment.untouched.result(onlySide: 1), .onOneSide)
    }

    func testExplainsWhatItHeard() {
        func report(_ sides: SoundSides, lufs: Double = -18, clipped: Int = 0) -> SoundReport {
            SoundReport(gainDB: 0, sides: sides, peakLeft: 9000, peakRight: 9000, clippedSamples: clipped, lufs: lufs, busiestSeconds: 0)
        }
        XCTAssertEqual(report(stereo).finding, "This movie is at a normal volume.")
        XCTAssertFalse(report(stereo).couldBeBetter, "real stereo at a normal volume needs nothing")
        XCTAssertFalse(report(SoundSides(correlation: 0.99)).couldBeBetter, "neither does mono")
        XCTAssertTrue(report(stereo, lufs: -30).couldBeBetter)
        for (sides, words) in [(oneSide, "one side only"), (unevenMono, "left one is louder"), (upsideDown, "cancel")] {
            XCTAssertTrue(report(sides).couldBeBetter)
            XCTAssertTrue(report(sides).finding.contains(words), report(sides).finding)
        }
        XCTAssertEqual(report(oneSide).summary(after: SoundTreatment()), "Sound was on one side, now on both")
        XCTAssertEqual(report(oneSide).summary(after: .untouched), "Sound is on one side only")
        XCTAssertEqual(report(stereo, clipped: 500).summary(after: SoundTreatment()), "Some loud moments are distorted")
    }

    func testDescribesTheTreatment() {
        XCTAssertEqual(SoundTreatment().summary, "Automatic volume")
        XCTAssertEqual(SoundTreatment.untouched.summary, "Saved exactly as captured")
        XCTAssertEqual(SoundTreatment(mode: .manual, gainDB: 5, reducesNoise: true, channels: .swapped, balanceDB: -3).summary,
                       "Your volume, +5 dB, swap left and right, balance left +3 dB, less hiss")
    }
}
