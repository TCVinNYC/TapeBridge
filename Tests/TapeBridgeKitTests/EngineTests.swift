import XCTest
@testable import TapeBridgeKit

final class EngineTests: XCTestCase {
    func testReadsEvents() throws {
        let line = "METRICS elapsed=10.00 frames=300 incomplete=2 errors=1 peak_l=32768 peak_r=20 gain_db=-3.0 difference=6.0 correlation=0.950 clipped=12 video_bytes=5000000"
        guard case .metrics(let metrics) = EngineEvent(line: line) else { return XCTFail("not read") }
        XCTAssertEqual(metrics.seconds(pal: false), 10.01, accuracy: 0.001)
        XCTAssertEqual([metrics.incompleteFields, metrics.usbErrors, metrics.peakLeft, metrics.peakRight, metrics.clippedSamples], [2, 1, 32768, 20, 12])
        XCTAssertEqual([metrics.gainDB, metrics.differenceDB, metrics.correlation], [-3, 6, 0.95])
        XCTAssertEqual(EngineEvent(line: "END reason=disk_full"), .ended(.diskFull))
        XCTAssertEqual(EngineEvent(line: "ERROR code=adapter_busy"), .failed(.adapterBusy))
        XCTAssertNil(EngineEvent(line: "METRICS elapsed=nan frames=10"))
        XCTAssertNil(EngineEvent(line: "SOMETHING new=1"))
        guard case .sound(let report) = EngineEvent(line: "SOUND gain_db=5.200 only_side=-1 peak_l=9000 peak_r=8000 lufs=-23.20 difference=1.50 correlation=0.420 busiest=61.5 clipped=0") else { return XCTFail("not read") }
        XCTAssertEqual(report, SoundReport(gainDB: 5.2, sides: SoundSides(differenceDB: 1.5, correlation: 0.42), peakLeft: 9000, peakRight: 8000, clippedSamples: 0, lufs: -23.2, busiestSeconds: 61.5))
        XCTAssertEqual(report.summary(after: SoundTreatment()), "Sound turned up 5 dB, no distortion")
        guard case .sound(let oneSided) = EngineEvent(line: "SOUND gain_db=0 only_side=1 peak_l=3 peak_r=8000 lufs=-18 difference=-60 correlation=0 busiest=0 clipped=0") else { return XCTFail("not read") }
        XCTAssertEqual(oneSided.sides.onlySide, 1)

        XCTAssertEqual(EngineEvent(line: "CLIP seconds=61.500 width=720 height=480 shape=8/9 rate=60000/1001 interlaced=1 hdr=0 picture=mpeg2video sound=none"),
                       .clip(ClipInfo(seconds: 61.5, width: 720, height: 480, pixelShape: .init(8, 9), rate: .init(60000, 1001), isInterlaced: true, pictureCodec: "mpeg2video", soundCodec: nil)))
        XCTAssertEqual(EngineEvent(line: "PROGRESS seconds=2.5"), .progress(seconds: 2.5))
        XCTAssertNil(EngineEvent(line: "CLIP seconds=0 width=0 height=480 shape=1/0 rate=0/0"), "nothing that could be divided by zero")
    }

    /// The first two are readings from a real USBTV007 playing an NTSC tape.
    func testRecognisesTheWrongTVSystem() {
        func metrics(_ elapsed: Double, _ frames: Int, _ incomplete: Int) -> CaptureMetrics {
            CaptureMetrics(elapsed: elapsed, frames: frames, incompleteFields: incomplete, usbErrors: 0, peakLeft: 0, peakRight: 0, gainDB: 0, differenceDB: 0, correlation: 0, clippedSamples: 0, videoBytes: 0)
        }
        XCTAssertTrue(metrics(4.77, 0, 283).looksLikeOtherSystem(pal: true))
        XCTAssertFalse(metrics(5.77, 172, 0).looksLikeOtherSystem(pal: false))
        XCTAssertTrue(metrics(4, 100, 0).looksLikeOtherSystem(pal: false))
        XCTAssertFalse(metrics(4, 100, 0).looksLikeOtherSystem(pal: true))
        XCTAssertFalse(metrics(4, 0, 0).looksLikeOtherSystem(pal: true), "no signal is not the wrong signal")
        XCTAssertFalse(metrics(0.5, 0, 30).looksLikeOtherSystem(pal: true), "too early to tell")
    }

    func testAnOriginalIsUntouchedButItsMP4IsNot() {
        var settings = RecordingSettings()
        settings.goal = .archive
        let master = URL(fileURLWithPath: "/a.mkv"), report = SoundReport(gainDB: 0, sides: SoundSides(onlySide: 0, differenceDB: 60), peakLeft: 9000, peakRight: 0, clippedSamples: 0, lufs: -21.5, busiestSeconds: 12)
        func value(_ name: String, _ command: EngineCommand) -> String? { command.arguments.firstIndex(of: name).map { command.arguments[$0 + 1] } }
        func sound(_ command: EngineCommand) -> String? { value("--sound", command) }
        XCTAssertEqual(sound(.record(to: master, from: .simulated(scene: 1), settings: settings, crop: nil)), "original")
        XCTAssertEqual(sound(.copy(master, to: master, settings: settings, crop: nil, report: report)), "automatic")
        settings.goal = .edit
        XCTAssertEqual(sound(.record(to: master, from: .simulated(scene: 1), settings: settings, crop: nil)), "automatic")
        XCTAssertEqual(sound(.copy(master, to: master, settings: settings, crop: nil, report: report)), "original", "already treated")
        let changes = ["--crop", "--clean-picture", "--sharpen"], crop = CropRect(x: 0, y: 0, width: 704, height: 480)
        func changed(_ command: EngineCommand) -> [String] { changes.filter(command.arguments.contains) }
        settings.goal = .archive
        settings.reducesPictureNoise = true
        settings.look.sharpness = 20
        for type in FileType.allCases {
            settings.archiveType = type
            settings.includesChanges = false
            let original = EngineCommand.record(to: master, from: .simulated(scene: 1), settings: settings, crop: crop), copy = EngineCommand.copy(master, to: master, settings: settings, crop: crop, report: report)
            XCTAssertEqual([changed(original), changed(copy)], [[], changes], type.rawValue)
            XCTAssertEqual(value("--container", original), type.rawValue)
            XCTAssertNil(original.colours)
            settings.includesChanges = true
            let changedOne = EngineCommand.record(to: master, from: .simulated(scene: 1), settings: settings, crop: crop), itsCopy = EngineCommand.copy(master, to: master, settings: settings, crop: crop, report: report)
            XCTAssertEqual([changed(changedOne), changed(itsCopy)], [changes, []], "\(type.rawValue): nothing is done twice")
            XCTAssertEqual([sound(changedOne), sound(itsCopy)], ["automatic", "original"])
        }
        settings.includesChanges = false
        settings.goal = .watch
        settings.sound = SoundTreatment(mode: .manual, gainDB: -4, reducesNoise: true, channels: .swapped, balanceDB: 3)
        let command = EngineCommand.record(to: master, from: .simulated(scene: 1), settings: settings, crop: nil)
        XCTAssertEqual([sound(command), value("--gain-db", command)], ["manual", "-4"])
        XCTAssertTrue(command.arguments.contains("--clean-sound"))
        XCTAssertEqual([value("--channels", command), value("--balance-db", command)], ["swapped", "-3"], "the engine counts balance the other way")
        XCTAssertEqual(value("--sound-offset-ms", .fixSound(of: master, to: master, treatment: settings.sound, delayMS: -120, report: report)), "-120")
        XCTAssertEqual(value("--levels", .fixSound(of: master, to: master, treatment: settings.sound, report: report)), "9000:0:-21.5:60.0:0.0:12.0")
    }

    /// Runs the real engine with the app's own command lines, so the two can't drift apart.
    /// scripts/test.sh sets TAPEBRIDGE_ENGINE; plain `swift test` skips this.
    func testTheRealEngineAcceptsEveryGoal() throws {
        guard let path = ProcessInfo.processInfo.environment["TAPEBRIDGE_ENGINE"] else { throw XCTSkip("TAPEBRIDGE_ENGINE isn't set") }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        var controls: [Pipe] = [] // a recording ends when its own one closes
        func start(_ command: EngineCommand) throws -> (Process, Pipe) {
            let process = Process(), output = Pipe()
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = command.arguments
            process.standardOutput = output
            controls.append(Pipe())
            process.standardInput = controls.last
            try process.run()
            return (process, output)
        }
        func events(_ run: (Process, Pipe)) -> [EngineEvent] {
            let text = String(decoding: run.1.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            run.0.waitUntilExit()
            return text.split(separator: "\n").compactMap { EngineEvent(line: String($0)) }
        }
        var settings = RecordingSettings()
        settings.reducesPictureNoise = true
        settings.sound.reducesNoise = true
        settings.look.sharpness = 30
        let choices = RecordingGoal.allCases.flatMap { goal in (goal == .archive ? FileType.allCases : [.mkv]).flatMap { type in [false, true].map { (goal: goal, type: type, includesChanges: $0) } } }
        let commands = choices.filter { [.edit, .archive].contains($0.goal) || !$0.includesChanges }.map { choice in
            (settings.goal, settings.archiveType, settings.includesChanges) = choice
            if choice.goal == .custom { settings.custom.change(to: .mkv) }
            let goal = choice.goal, url = folder.appendingPathComponent("\(goal.rawValue)-\(choice.includesChanges).\(settings.format.fileType.rawValue)")
            let command = EngineCommand.record(to: url, from: .simulated(scene: 1), settings: settings, crop: settings.crop(blackEdges: EdgeTrim(top: 56, bottom: 56)))
            return (goal, url, command.adding("--seconds", "1"))
        }
        // They play in real time, so no more at once than this Mac can keep up with.
        let atOnce = max(1, ProcessInfo.processInfo.activeProcessorCount / 3)
        typealias Run = (RecordingGoal, URL, Result<(Process, Pipe), Error>)
        let runs = stride(from: 0, to: commands.count, by: atOnce).lazy.flatMap { (first: Int) -> [Run] in
            commands[first..<min(first + atOnce, commands.count)].map { goal, url, command in (goal, url, Result { try start(command) }) }
        }
        for (goal, url, started) in runs {
            let run = try started.get()
            let seen = events(run)
            XCTAssertTrue(seen.contains { if case .saved(let frames) = $0 { return frames > 20 } else { return false } }, "\(goal) wasn't saved")
            XCTAssertTrue(seen.contains(.ended(.timeLimit)), "\(goal)")
            XCTAssertTrue(FileManager.default.fileExists(atPath: url.path), "\(goal)")
            guard url.lastPathComponent == "archive-false.mkv", let report = seen.compactMap({ if case .sound(let report) = $0 { return report } else { return nil } }).first else { continue }
            (settings.goal, settings.archiveType, settings.includesChanges, settings.look) = (goal, .mkv, false, Look())
            let copy = folder.appendingPathComponent("archive.mp4")
            _ = events(try start(.copy(url, to: copy, settings: settings, crop: nil, report: report)))
            XCTAssertTrue(FileManager.default.fileExists(atPath: copy.path))

            guard case .sound(let heard)? = events(try start(.measure(copy))).first else { return XCTFail("not measured") }
            XCTAssertEqual(heard.lufs, -18, accuracy: 0.7)
            for channels in SoundChannels.allCases {
                let new = folder.appendingPathComponent("\(channels).mp4")
                let treatment = SoundTreatment(mode: .manual, gainDB: 3, channels: channels, balanceDB: 2)
                _ = events(try start(.fixSound(of: copy, to: new, treatment: treatment, delayMS: 100, report: heard)))
                XCTAssertTrue(FileManager.default.fileExists(atPath: new.path), "\(channels)")
            }
            guard case .clip(let info)? = events(try start(.inspect(copy))).first else { return XCTFail("not inspected") }
            XCTAssertEqual([info.pictureCodec, info.soundCodec], ["h264", "aac"])
            for format in ClipEdit.Format.allCases {
                var edit = ClipEdit()
                (edit.from, edit.to, edit.trim, edit.shape, edit.enlargement, edit.delayMS, edit.format) = (0.2, 0.8, EdgeTrim(top: 8, bottom: 8), .wide, 2, -100, format)
                (edit.sound, edit.look, edit.reducesPictureNoise) = (SoundTreatment(mode: .even, reducesNoise: true), Look(sharpness: 40), true)
                let new = folder.appendingPathComponent("rendered.\(format.fileExtension)")
                _ = events(try start(.render(copy, info: info, to: new, edit: edit, report: heard)))
                guard case .clip(let rendered)? = events(try start(.inspect(new))).first else { return XCTFail("not rendered as \(format)") }
                XCTAssertEqual([rendered.width, rendered.height], [info.width * 2, (info.height - 16) * 2])
                XCTAssertEqual(rendered.seconds, 0.6, accuracy: 0.06)
            }
        }
    }
}
