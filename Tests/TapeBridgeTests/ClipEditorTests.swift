import XCTest
@testable import TapeBridge
import TapeBridgeKit

/// Opens, plays, changes and saves a real clip, with the real engine.
/// scripts/test.sh sets TAPEBRIDGE_ENGINE; plain `swift test` skips these.
final class ClipEditorTests: XCTestCase {
    private static let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tapebridge-tests-\(UUID().uuidString)", isDirectory: true)
    private static let seconds = 4.0
    private var clip: URL!, editor: ClipEditor!

    override func setUpWithError() throws {
        guard ProcessInfo.processInfo.environment["TAPEBRIDGE_ENGINE"] != nil else { throw XCTSkip("TAPEBRIDGE_ENGINE isn't set") }
        let original = Self.folder.appendingPathComponent("original.mp4")
        if !FileManager.default.fileExists(atPath: original.path) {
            try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
            var settings = RecordingSettings(), isDone = false
            settings.stop = .manual
            settings.sound = .untouched
            let command = EngineCommand.record(to: original, from: .simulated(scene: 1), settings: settings, crop: nil).adding("--seconds", String(Int(Self.seconds)))
            let engine = try EngineProcess(command, callbacks: .init(event: { _ in }, log: { _ in }, exited: { _ in isDone = true }))
            engine.start()
            wait("a clip to work on") { isDone }
        }
        let place = Self.folder.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        clip = place.appendingPathComponent("Holiday.mp4")
        try FileManager.default.copyItem(at: original, to: clip)
        editor = ClipEditor(models: ModelStore(folder: place.appendingPathComponent("Models"), catalogue: []))
        editor.player.isMuted = true
        editor.open(clip)
        wait("open") { self.editor.isReady && self.editor.report != nil && !self.editor.filmstrip.isEmpty && !self.editor.player.picture.isEmpty }
    }
    override func tearDown() { editor?.close() }
    override class func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private func wait(_ what: String, seconds: Double = 20, until isDone: () -> Bool, line: UInt = #line) {
        let end = Date() + seconds
        while !isDone() && Date() < end { RunLoop.main.run(until: Date() + 0.01) }
        XCTAssertTrue(isDone(), "gave up waiting: \(what)", line: line)
    }
    private func info(_ movie: URL) throws -> ClipInfo {
        var found: ClipInfo?, isDone = false
        let engine = try EngineProcess(.inspect(movie), callbacks: .init(event: { if case .clip(let info) = $0 { found = info } }, log: { _ in }, exited: { _ in isDone = true }))
        engine.start()
        wait("inspecting") { isDone }
        return try XCTUnwrap(found)
    }
    private func save(line: UInt = #line) throws -> URL {
        editor.save()
        var saved: URL?
        wait("saved", seconds: 60, until: { if case .done(let file) = self.editor.step { saved = file }; if case .failed = self.editor.step { return true }; return saved != nil }, line: line)
        return try XCTUnwrap(saved, "\(editor.step)", line: line)
    }

    // MARK: Opening

    func testOpeningFindsOutAboutTheClip() throws {
        let info = try XCTUnwrap(editor.info)
        XCTAssertEqual(info.seconds, Self.seconds, accuracy: 0.2)
        XCTAssertEqual(editor.filmstrip.count, ClipSampler.count)
        XCTAssertFalse(editor.canSave && !editor.edit.changesSound, "nothing has been chosen yet")

        let page = clip.deletingLastPathComponent().appendingPathComponent("page.mp4")
        try Data("not a movie".utf8).write(to: page)
        editor.open(page)
        wait("refused") { self.editor.problem != nil }
        XCTAssertNil(editor.info)
        editor.open(page)
        editor.open(clip)
        wait("the newest one opens") { self.editor.isReady }
        XCTAssertNil(editor.problem)
    }

    // MARK: Playing

    func testPlaysInStepAndStaysInsideTheChosenPart() {
        let player = editor.player
        editor.setStart(1)
        editor.setEnd(2)
        XCTAssertEqual(player.clock.position, 1, accuracy: 0.05)
        wait("there") { player.still != nil }
        let begin = Date()
        player.play()
        var moments: [(Double, Double)] = []
        let watching = player.clock.$position.dropFirst().sink { moments.append((Date().timeIntervalSince(begin), $0)) }
        // GitHub's virtual Macs can't keep time well enough to show every picture, whatever the app does.
        var ticks: [Date] = []
        let timer = Timer(timeInterval: 1 / 120, repeats: true) { _ in ticks.append(Date()) }
        RunLoop.main.add(timer, forMode: .common)
        wait("played for a while") { Date().timeIntervalSince(begin) > 3 }
        timer.invalidate()
        watching.cancel()
        player.pause()
        XCTAssertTrue(moments.allSatisfy { $0.1 > 0.95 && $0.1 < 2.05 }, "outside: \(moments.map(\.1).filter { $0 <= 0.95 || $0 >= 2.05 })")
        XCTAssertTrue(zip(moments, moments.dropFirst()).contains { $0.1 - $1.1 > 0.5 }, "starts over at the end, however few pictures are shown")
        let steps = zip(moments, moments.dropFirst()).map { $1.1 - $0.1 }.filter { $0 > 0 }.sorted(), one = 1 / editor.info!.rate.value
        let gaps = zip(ticks, ticks.dropFirst()).map { $1.timeIntervalSince($0) }.sorted()
        if gaps[gaps.count / 2] < one * 0.75 {
            XCTAssertEqual(steps[steps.count / 2], one, accuracy: 0.002, "every picture is shown, not every second one")
            XCTAssertGreaterThan(moments.count, 100, "smooth enough to watch")
        } else {
            XCTAssertGreaterThan(moments.count, ticks.count / 3, "as smooth as this Mac allows")
        }
        let position = player.clock.position
        RunLoop.main.run(until: Date() + 0.3)
        XCTAssertEqual(player.clock.position, position, accuracy: one / 2, "paused means paused, on the nearest picture")
    }

    func testStepsOnePictureAtATime() {
        let player = editor.player
        player.seek(to: 2)
        wait("there") { player.still != nil }
        let start = player.clock.position, one = 1 / editor.info!.rate.value
        player.stepPicture(1)
        XCTAssertEqual(player.clock.position, start + one, accuracy: 0.002)
        for _ in 0..<2 { player.stepPicture(-1); wait("back") { player.still != nil } }
        XCTAssertEqual(player.clock.position, start - one, accuracy: 0.002)
    }

    func testOnlyTheLastOfManySeeksCounts() {
        for i in 0..<40 { editor.player.seek(to: Double(i) * 0.09) }
        wait("settled") { self.editor.player.still != nil && abs(self.editor.player.clock.position - 3.51) < 0.02 }
    }

    func testThePlayheadFollowsAnEndThatIsDragged() {
        for pause in [0.0, 0.01, 0.03, 0.06, 0.1, 0.3] {
            editor.setEnd(nil)
            editor.player.seek(to: 0)
            editor.player.play()
            RunLoop.main.run(until: Date() + 0.2)
            for end in [3.8, 2.4] {
                editor.player.pause()
                editor.setEnd(end)
                editor.player.seek(to: editor.edit.end(of: editor.info!))
                RunLoop.main.run(until: Date() + pause)
            }
            wait("settled") { self.editor.player.still != nil }
            XCTAssertEqual(editor.player.clock.position, 2.4, accuracy: 0.05, "after \(pause) s")
        }
    }

    // MARK: Changing and saving

    func testSavingNeverTouchesTheOriginal() throws {
        let before = try Data(contentsOf: clip)
        editor.edit.sound = SoundTreatment(mode: .manual, gainDB: -6)
        editor.edit.delayMS = 100
        let louder = try save()
        XCTAssertEqual(louder.lastPathComponent, "Holiday (improved).mp4")
        XCTAssertEqual(try info(louder).seconds, Self.seconds, accuracy: 0.2)

        editor.continueEditing()
        editor.edit.look = Look(contrast: 30, sharpness: 30)
        editor.edit.trim = EdgeTrim(top: 8, bottom: 8, left: 10, right: 10)
        editor.setStart(1)
        editor.choose(.plain)
        XCTAssertEqual(editor.edit.enlargement, 2)
        let second = try save(), result = try info(second)
        XCTAssertEqual(second.lastPathComponent, "Holiday (improved) 2.mp4")
        XCTAssertEqual([result.width, result.height], [1400, 928])
        XCTAssertEqual(result.seconds, Self.seconds - 1, accuracy: 0.2)
        XCTAssertEqual(try Data(contentsOf: clip), before)

        editor.compareResult()
        wait("both play") { self.editor.player.picture.after?.image.extent.width == 1400 && self.editor.player.isPlaying }
    }

    func testThePreviewLooksLikeTheSavedMovie() throws {
        let renderer = try XCTUnwrap(ComparisonRenderer())
        func colours(_ version: ComparisonPicture.Version?) throws -> [Double] { // the average of each part of the picture
            let pixels = renderer.pixels(renderer.image(before: try XCTUnwrap(version), after: nil, divider: 1, size: CGSize(width: 12, height: 8)), width: 12, height: 8)
            return pixels.enumerated().filter { $0.offset % 4 != 3 }.map { Double($0.element) }
        }
        editor.player.seek(to: 1)
        wait("there") { self.editor.player.still != nil }
        let original = try colours(editor.player.picture.before)
        editor.edit.look = Look(brightness: 35, contrast: 40, shadows: 20, blacks: 20, colour: 50, warmth: 60, tint: -30, sharpness: 50)
        editor.edit.sound = .untouched
        let preview = try colours(editor.player.picture.after)
        editor.open(try save())
        wait("the new movie") { self.editor.isReady && self.editor.player.still != nil }
        editor.player.seek(to: 1)
        wait("there") { self.editor.player.still != nil }
        let saved = try colours(editor.player.picture.before)
        XCTAssertGreaterThan(zip(original, preview).map { abs($0 - $1) }.max() ?? 0, 30, "the change can be seen")
        let differences: [Double] = zip(preview, saved).map { abs($0 - $1) }
        XCTAssertLessThan(differences.reduce(0, +) / Double(saved.count), 3)
    }

    func testNoiseReductionAndCutEdgesCanBeSeen() throws {
        let renderer = try XCTUnwrap(ComparisonRenderer()), player = editor.player
        /// How much neighbouring points differ in a calm part of the picture.
        func grain(_ version: ComparisonPicture.Version?) throws -> Double {
            let pixels = renderer.pixels(renderer.image(before: try XCTUnwrap(version), after: nil, divider: 1, size: CGSize(width: 720, height: 480)), width: 720, height: 480)
            var total = 0, count = 0
            for y in 80..<140 {
                for x in 450..<700 {
                    let point = (y * 720 + x) * 4 + 1
                    total += abs(Int(pixels[point]) - Int(pixels[point - 4]))
                    count += 1
                }
            }
            return Double(total) / Double(count)
        }
        editor.edit.reducesPictureNoise = true
        player.seek(to: 1)
        wait("there") { player.still != nil && player.picture.after != nil }
        XCTAssertLessThan(try grain(player.picture.after), try grain(player.picture.before) * 0.8)
        player.play()
        wait("both versions play") { player.clock.position > 1.5 }
        player.pause()

        editor.edit.trim = EdgeTrim(top: 8, left: 10)
        XCTAssertEqual(player.picture.after?.crop, CropRect(x: 10, y: 8, width: 710, height: 472))
        player.showsCutEdges = true
        XCTAssertNil(player.picture.after?.crop)
        XCTAssertNil(player.picture.before?.crop)
    }

    func testAModelImprovesEveryPicture() throws {
        let model = try editor.models.add(XCTUnwrap(Bundle.module.url(forResource: "Fixtures/tiny-compact.pth", withExtension: nil)))
        editor.choose(.model(model.id))
        XCTAssertEqual(editor.sizes, [1, 2])
        wait("the still picture") { self.editor.still == .showing }
        XCTAssertNotNil(editor.estimatedSeconds)
        XCTAssertEqual(editor.player.picture.after?.image.extent.width, 1440)

        editor.setEnd(1.5)
        editor.strength = 50
        wait("a new still picture is under way") { self.editor.still == .working }
        XCTAssertFalse(editor.canTry, "its speed isn't known yet")
        wait("its speed is known") { self.editor.canTry }
        editor.player.stepPicture(1)
        wait("another is under way") { self.editor.still == .working || self.editor.still == .showing }
        editor.tryIt()
        XCTAssertEqual(editor.still, .none, "nothing is left unfinished")
        wait("tried", seconds: 60) { self.editor.trial == .showing }
        wait("both are shown") { self.editor.player.picture.after?.image.extent.width == 1440 }
        editor.edit.look.warmth = 20
        XCTAssertEqual(editor.trial, .none, "the try no longer shows what would be saved")

        editor.edit.trim = EdgeTrim(top: 2, bottom: 0, left: 6, right: 0)
        let result = try info(save())
        XCTAssertEqual([result.width, result.height], [1428, 956])
        XCTAssertEqual(result.seconds, 1.5, accuracy: 0.1)
        XCTAssertEqual(result.rate, editor.info?.rate)
    }

    func testCancellingLeavesNothingBehind() throws {
        let place = clip.deletingLastPathComponent(), before = try FileManager.default.contentsOfDirectory(atPath: place.path).sorted()
        let model = try editor.models.add(XCTUnwrap(Bundle.module.url(forResource: "Fixtures/tiny-plksr.safetensors", withExtension: nil)))
        editor.choose(.model(model.id))
        editor.save()
        wait("under way") { if case .saving(let fraction?, _) = self.editor.step { return fraction > 0 } else { return false } }
        editor.cancelSaving()
        XCTAssertEqual(editor.step, .editing)
        editor.models.delete(model)
        try? FileManager.default.removeItem(at: place.appendingPathComponent("Models"))
        wait("cleaned up") { (try? FileManager.default.contentsOfDirectory(atPath: place.path).sorted()) == before }
        XCTAssertFalse(editor.canSave, "a model that is gone can't be used")
    }
}

final class ComparisonTests: XCTestCase {
    /// Red above blue, 8 x 8.
    private func picture() throws -> CVPixelBuffer {
        let picture = try PicturePool(width: 8, height: 8).take()
        picture.withBytes(readOnly: false) { start, row in
            for y in 0..<8 { for x in 0..<8 { start.storeBytes(of: (y < 4 ? 0xFFC8_0000 : 0xFF00_00C8 as UInt32), toByteOffset: y * row + x * 4, as: UInt32.self) } }
        }
        return picture
    }

    func testDrawsBeforeOnTheLeftAndAfterOnTheRight() throws {
        let renderer = try XCTUnwrap(ComparisonRenderer()), picture = try picture()
        let image = renderer.image(before: .init(picture), after: .init(picture, look: Look(colour: -100)), divider: 0.5, size: CGSize(width: 64, height: 64))
        let pixels = [UInt8](renderer.pixels(image, width: 64, height: 64))
        func pixel(_ x: Int, _ y: Int) -> [Int] { pixels[((y * 64 + x) * 4)..<((y * 64 + x) * 4 + 3)].map(Int.init) } // blue, green, red
        XCTAssertEqual(pixel(8, 4), [0, 0, 200], "the top is still at the top")
        XCTAssertEqual(pixel(8, 60), [200, 0, 0])
        let grey = pixel(56, 4)
        XCTAssertEqual(Set(grey).count, 1, "no colour left: \(grey)")
        XCTAssertEqual(grey[0], 60, accuracy: 3)
    }

    func testTheEdgesAreCutFromTheRightSide() throws {
        let renderer = try XCTUnwrap(ComparisonRenderer())
        let image = renderer.image(before: .init(try picture(), crop: CropRect(x: 0, y: 4, width: 8, height: 4)), after: nil, divider: 0, size: CGSize(width: 16, height: 16))
        XCTAssertEqual([UInt8](renderer.pixels(image, width: 16, height: 16).prefix(4)), [200, 0, 0, 255], "only the blue part is left")
    }
}
