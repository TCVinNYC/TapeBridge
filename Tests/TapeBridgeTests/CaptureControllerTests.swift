import XCTest
@testable import TapeBridge
import TapeBridgeKit

/// Drives the real controller and the real engine with a simulated tape.
/// scripts/test.sh sets TAPEBRIDGE_ENGINE; plain `swift test` skips these.
final class CaptureControllerTests: XCTestCase {
    private var capture: CaptureController!
    private var folder: URL!
    private let preferences = "dev.tapebridge.tests"

    override func setUpWithError() throws {
        guard ProcessInfo.processInfo.environment["TAPEBRIDGE_ENGINE"] != nil else { throw XCTSkip("TAPEBRIDGE_ENGINE isn't set") }
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        begin()
    }

    private func begin(scene: Int = 1, environment: [String: String] = [:]) {
        UserDefaults.standard.removePersistentDomain(forName: preferences)
        capture = CaptureController(environment: ["TAPEBRIDGE_SIMULATE": String(scene), "TAPEBRIDGE_PREFERENCES": preferences].merging(environment) { $1 })
        capture.update { $0.folder = self.folder.path }
        capture.rename("Test")
        capture.begin()
        wait("live") { self.capture.phase == .live }
    }

    private func quit() {
        guard !capture.prepareToQuit() else { return }
        var isDone = false
        capture.readyToQuit = { isDone = true }
        wait("quitting") { isDone }
    }

    override func tearDown() {
        guard capture != nil else { return }
        quit()
        UserDefaults.standard.removePersistentDomain(forName: preferences)
        try? FileManager.default.removeItem(at: folder)
    }

    func testRecordingLocksEverythingThenSavesAMasterAndItsCopy() {
        capture.update { $0.goal = .archive }
        startRecording()
        let settings = capture.settings
        capture.update { $0.goal = .share; $0.pal = true }
        capture.choose(.automatic)
        capture.rename("Changed")
        capture.reconnect()
        XCTAssertEqual(capture.settings, settings)
        XCTAssertEqual(capture.choice, .simulated)
        XCTAssertEqual(capture.tapeName, "Test")
        XCTAssertEqual(capture.phase, .recording)

        capture.stopRecording()
        wait("saved") { self.capture.saved != nil }
        XCTAssertNil(capture.saved?.note, "stopping by hand needs no explanation")
        XCTAssertEqual(capture.saved?.endedEarly, false)
        XCTAssertGreaterThan(capture.saved?.seconds ?? 0, 1)
        wait("copied") { self.capture.saved?.copy == .done(self.folder.appendingPathComponent("Test.mp4")) }
        XCTAssertEqual(files, ["Test.mkv", "Test.mp4"])
        wait("live again") { self.capture.phase == .live }
        XCTAssertEqual(capture.movieURL.lastPathComponent, "Test 2.mkv")
        XCTAssertTrue(capture.isNameTaken)
    }

    func testAnUnexpectedEndIsExplainedAndNothingIsLost() throws {
        startRecording()
        // Losing the encoder is the harshest thing that can happen: the engine must end and own up to it.
        try killEncoder()
        wait("explained") { self.capture.message != nil }
        XCTAssertNil(capture.saved)
        XCTAssertTrue(files.contains { $0.hasPrefix("Test.mp4.audio-") }, "the sound captured so far is kept")
        wait("live again") { self.capture.phase == .live }
    }

    /// Every announcement redraws the menus, even one that is open.
    func testNothingIsAnnouncedWhileNothingChanges() {
        wait("settled") { self.capture.blackEdges != nil && !self.capture.findings.isSilent }
        RunLoop.main.run(until: Date() + 1)
        var announcements = 0
        let watching = capture.objectWillChange.sink { announcements += 1 }
        // Something else on this Mac may be filling the disk, and that is worth announcing.
        let watchingSpace = capture.$freeBytes.dropFirst().sink { _ in announcements -= 1 }
        RunLoop.main.run(until: Date() + 3.5)
        watching.cancel()
        watchingSpace.cancel()
        XCTAssertLessThanOrEqual(announcements, 1)
    }

    func testMenusOnlyChangeWhenARecordingStartsOrEnds() {
        let menus = MenuState(capture)
        var seen: [MenuState.Items] = []
        let watching = menus.$items.sink { seen.append($0) }
        startRecording()
        RunLoop.main.run(until: Date() + 1.5)
        XCTAssertEqual(seen.count, 3, "live, starting, recording")
        XCTAssertTrue(menus.items.isRecording && menus.items.isBusy && !menus.items.canRecord)
        capture.stopRecording()
        wait("live again") { self.capture.phase == .live }
        RunLoop.main.run(until: Date() + 0.1)
        XCTAssertTrue(menus.items.canRecord && !menus.items.isBusy)
        watching.cancel()
    }

    func testNoiseReductionCanBeSeenBeforeAndDuringARecording() throws {
        XCTAssertNil(capture.preview.picture?.cleaned)
        capture.update { $0.reducesPictureNoise = true }
        wait("both versions") { self.capture.preview.picture?.cleaned != nil }
        startRecording()
        wait("both versions while recording") { self.capture.preview.picture?.cleaned != nil }
        capture.stopRecording()
        wait("saved") { self.capture.saved != nil }
        wait("live again") { self.capture.phase == .live && self.capture.preview.picture?.cleaned != nil }
        capture.update { $0.goal = .archive; $0.alsoMakeMP4 = false }
        wait("one version, because nothing is changed") { self.capture.preview.picture?.cleaned == nil }
    }

    func testAnArchiveCanBeAnyKindOfFile() {
        for type in FileType.allCases {
            capture.update { $0.goal = .archive; $0.archiveType = type; $0.includesChanges = true; $0.alsoMakeMP4 = false }
            capture.rename(type.rawValue)
            startRecording()
            capture.stopRecording()
            wait("saved") { self.capture.saved?.url.lastPathComponent == "\(type.rawValue).\(type.rawValue)" }
            wait("live again") { self.capture.phase == .live }
        }
        XCTAssertEqual(files, ["mkv.mkv", "mov.mov", "mp4.mp4"])
    }

    func testQuittingSavesTheRecordingFirst() {
        startRecording()
        var isReady = false
        capture.readyToQuit = { isReady = true }
        XCTAssertFalse(capture.prepareToQuit())
        wait("ready to quit") { isReady }
        XCTAssertEqual(files, ["Test.mp4"])
    }

    func testChangingAPresetDoesNotInterruptThePicture() {
        for goal in RecordingGoal.allCases { capture.update { $0.goal = goal } }
        capture.update { $0.widescreen = true; $0.sound = SoundTreatment(mode: .even); $0.reducesPictureNoise = true; $0.stop = .manual }
        XCTAssertEqual(capture.phase, .live)
        capture.update { $0.svideo = true }
        XCTAssertEqual(capture.phase, .connecting, "only the cable and TV system need a restart")
    }

    func testABlankEndingIsCutOffAfterStoppingByItself() {
        quit()
        begin(scene: 4, environment: ["TAPEBRIDGE_TAPE_END_SECONDS": "9"]) // a tape that is over after 4 seconds
        capture.startRecording()
        wait("stopped by itself") { self.capture.saved != nil }
        XCTAssertEqual(capture.saved?.seconds ?? 0, 10, accuracy: 1.5, "4 seconds of tape and 6 of the blank ending")
        XCTAssertTrue(capture.saved?.note?.contains("6 seconds") == true, capture.saved?.note ?? "no note")
    }

    func testListeningMatchesWhatWillBeSaved() {
        var volume = LiveVolume()
        volume.follow(SoundTreatment(mode: .manual, gainDB: 20).plan(automaticGainDB: 0, sides: SoundSides(onlySide: 0, differenceDB: 60)))
        var last: (Float, Float) = (0, 0)
        for i in 0..<48_000 { last = volume.apply(i % 2 == 0 ? 0.5 : -0.5, 0) }
        XCTAssertEqual(abs(last.0), 0.794, accuracy: 0.001, "held back at -2 dB")
        XCTAssertEqual(last.0, last.1, "one-sided sound is heard on both")
        volume.follow(nil)
        for _ in 0..<48_000 { last = volume.apply(0.9, 0) }
        XCTAssertEqual(last.0, 0.9, accuracy: 0.001, "untouched means untouched")
        XCTAssertEqual(last.1, 0, accuracy: 0.000_01, "less than a 16-bit file can hold")
    }

    // MARK: -

    private var files: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted() }

    private func startRecording() {
        capture.startRecording()
        XCTAssertEqual(capture.phase, .starting)
        wait("recording") { self.capture.phase == .recording && self.capture.recordedSeconds > 1 }
    }

    private func wait(_ what: String, until isDone: () -> Bool, line: UInt = #line) {
        let end = Date() + 20
        while !isDone() && Date() < end { RunLoop.main.run(until: Date() + 0.02) }
        XCTAssertTrue(isDone(), "gave up waiting: \(what), \(capture.phase)", line: line)
    }

    /// Only ones this test started, through its own engine.
    private func killEncoder() throws {
        func children(of parent: Int32) throws -> [Int32] {
            let search = Process(), output = Pipe()
            search.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
            search.arguments = ["-P", String(parent)]
            search.standardOutput = output
            try search.run()
            return String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).split(separator: "\n").compactMap { Int32($0) }
        }
        let encoders = try children(of: getpid()).flatMap(children)
        XCTAssertFalse(encoders.isEmpty, "the encoder isn't running")
        encoders.forEach { Darwin.kill($0, SIGKILL) }
    }
}
