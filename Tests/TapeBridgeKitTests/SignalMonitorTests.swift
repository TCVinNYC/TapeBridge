import XCTest
@testable import TapeBridgeKit

final class SignalMonitorTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 0)
    private func metrics(left: Int = 9000, right: Int = 9000, gain: Double = 0, clipped: Int = 0, frames: Int = 30, incomplete: Int = 0) -> CaptureMetrics {
        CaptureMetrics(elapsed: 1, frames: frames, incompleteFields: incomplete, usbErrors: 0, peakLeft: left, peakRight: right,
                       gainDB: gain, differenceDB: 0, correlation: 0, clippedSamples: clipped, videoBytes: 0)
    }
    /// A camcorder's stopped screen: blue, with a row of buttons too large to count as blank.
    private let stoppedCamera = frame { x, y in y > 330 && x % 144 > 20 ? 200 : 41 }

    func testAStoppedCamcorderCountsAsTheEndOfTheTape() {
        XCTAssertFalse(stoppedCamera.isBlank)
        var monitor = SignalMonitor()
        for second in 0...300 {
            monitor.observe(metrics(left: 20, right: 20), savedGainDB: 0, at: start + Double(second))
            monitor.observe(stoppedCamera, at: start + Double(second))
        }
        XCTAssertGreaterThanOrEqual(monitor.idleSeconds(at: start + 301), 299)
    }

    func testAMovingOrAudibleTapeNeverCountsAsEnded() {
        var silentButMoving = SignalMonitor(), stillButAudible = SignalMonitor()
        let moving = (0..<5).map { (step: Int) -> PictureFrame in
            let shift = step * 40
            return frame { x, _ in UInt8((x + shift) % 200 + 20) }
        }
        for second in 0...300 {
            let now = start + Double(second)
            silentButMoving.observe(metrics(left: 0, right: 0), savedGainDB: 0, at: now)
            silentButMoving.observe(moving[second % 5], at: now)
            stillButAudible.observe(metrics(left: 0, right: 500), savedGainDB: 0, at: now)
            stillButAudible.observe(stoppedCamera, at: now)
        }
        XCTAssertLessThan(silentButMoving.idleSeconds(at: start + 301), 3)
        XCTAssertEqual(stillButAudible.idleSeconds(at: start + 301), 0)
    }

    func testSoundConditionsNeedToLast() {
        var monitor = SignalMonitor()
        monitor.observe(metrics(right: 10), savedGainDB: 0, at: start)
        XCTAssertFalse(monitor.findings.isOneSided)
        monitor.observe(metrics(right: 10), savedGainDB: 0, at: start + 4)
        XCTAssertEqual(monitor.findings.onlySide, 0)
        XCTAssertFalse(monitor.findings.isSilent)
        monitor.observe(metrics(left: 10, right: 10), savedGainDB: 0, at: start + 5)
        monitor.observe(metrics(left: 10, right: 10), savedGainDB: 0, at: start + 10)
        XCTAssertTrue(monitor.findings.isSilent)
        monitor.observe(metrics(), savedGainDB: 0, at: start + 11)
        XCTAssertFalse(monitor.findings.isSilent || monitor.findings.isOneSided)
    }

    func testNothingIsCalledFineBeforeItHasBeenHeard() {
        var monitor = SignalMonitor()
        monitor.observe(metrics(left: 20, right: 20), savedGainDB: 0, at: start)
        XCTAssertEqual(monitor.findings.soundInWords, "Checking…")
        monitor.observe(metrics(left: 20, right: 20), savedGainDB: 0, at: start + 5)
        XCTAssertEqual(monitor.findings.soundInWords, "No sound")
        monitor.observe(metrics(), savedGainDB: 0, at: start + 6)
        XCTAssertEqual(monitor.findings.soundInWords, "Sounds fine")
    }

    func testClippingIsReportedThenForgotten() {
        var monitor = SignalMonitor()
        monitor.observe(metrics(clipped: 5), savedGainDB: 0, at: start)
        XCTAssertFalse(monitor.findings.isClipping, "a stray click isn't distortion")
        monitor.observe(metrics(clipped: 400), savedGainDB: 0, at: start + 1)
        XCTAssertTrue(monitor.findings.isClipping)
        monitor.observe(metrics(clipped: 400), savedGainDB: 0, at: start + 7)
        XCTAssertFalse(monitor.findings.isClipping)
    }

    func testLevelsShowWhatWillBeSaved() {
        var monitor = SignalMonitor()
        monitor.observe(metrics(left: 14437, right: 10), savedGainDB: 4.12, at: start)
        XCTAssertEqual(monitor.levels.left, -3, accuracy: 0.05)
        XCTAssertEqual(monitor.levels.right, -60)
        monitor.observe(metrics(left: 14437), savedGainDB: 20, at: start)
        XCTAssertEqual(monitor.levels.left, -2, "loud moments are held back")
        monitor.observe(metrics(left: 32768), savedGainDB: nil, at: start)
        XCTAssertEqual(monitor.levels.left, 0, accuracy: 0.01, "untouched sound isn't")
        monitor.observe(metrics(frames: 95, incomplete: 10), savedGainDB: 0, at: start)
        XCTAssertEqual(monitor.findings.lostPercent, 5, accuracy: 0.01)
    }
}
