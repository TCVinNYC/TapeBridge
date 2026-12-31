import XCTest
@testable import TapeBridgeKit

final class SettingsTests: XCTestCase {
    func testSettingsSurviveSavingAndLoading() throws {
        for stop in StopRule.choices {
            var settings = RecordingSettings()
            settings.goal = .custom
            settings.custom.codec = .prores
            settings.custom.fileType = .mkv
            settings.archiveType = .mov
            settings.includesChanges = true
            settings.sound = SoundTreatment(mode: .manual, gainDB: -7, reducesNoise: true, channels: .swapped, balanceDB: -4)
            settings.trim = EdgeTrim(top: 2, bottom: 12)
            settings.reducesPictureNoise = true
            settings.nameStamp = .date
            settings.stop = stop
            settings.folder = "/tapes"
            XCTAssertEqual(try JSONDecoder().decode(RecordingSettings.self, from: JSONEncoder().encode(settings)), settings)
        }
    }

    func testSettingsFromOlderVersionsKeepEverythingStillValid() throws {
        let old = #"{"goal":"share","sound":"manual","gainDB":-6,"fixOneSidedSound":false,"lengthMinutes":90,"blankStopMinutes":0,"widescreen":true}"#
        let settings = try JSONDecoder().decode(RecordingSettings.self, from: Data(old.utf8))
        XCTAssertEqual(settings.goal, .share)
        XCTAssertEqual(settings.sound, SoundTreatment(mode: .manual, gainDB: -6))
        XCTAssertEqual(settings.stop, .after(minutes: 90))
        XCTAssertTrue(settings.widescreen)
        let unknown = try JSONDecoder().decode(RecordingSettings.self, from: Data(#"{"sound":"louder","gainDB":90,"widescreen":true}"#.utf8))
        XCTAssertEqual(unknown.sound, SoundTreatment(mode: .automatic, gainDB: 24), "a choice that doesn't exist falls back, and only that one")
        XCTAssertTrue(unknown.widescreen)
        let custom = try JSONDecoder().decode(RecordingSettings.self, from: Data(#"{"goal":"custom","custom":{"codec":"prores","resolution":"native","smoothMotion":true,"useBitrate":false,"crf":15,"videoKbps":6000,"audioKbps":320,"proresProfile":3}}"#.utf8))
        XCTAssertEqual([custom.format.crf, custom.format.audioKbps, custom.format.proresProfile], [15, 320, 3], "a new choice doesn't cost the old ones")
        XCTAssertEqual(custom.format.fileType, .mov)
        let never = try JSONDecoder().decode(RecordingSettings.self, from: Data(#"{"blankStopMinutes":0}"#.utf8))
        XCTAssertEqual(never.stop, .manual)
        XCTAssertEqual(try JSONDecoder().decode(RecordingSettings.self, from: Data("{}".utf8)), RecordingSettings())
    }

    func testOriginalsAreOnlyChangedOnRequest() {
        let edges = EdgeTrim(top: 56, bottom: 56), bars = CropRect(x: 0, y: 56, width: 720, height: 368)
        var settings = RecordingSettings()
        for goal in RecordingGoal.allCases {
            settings.goal = goal
            settings.alsoMakeMP4 = false
            XCTAssertEqual(settings.changesFile, ![.edit, .archive].contains(goal), goal.rawValue)
            XCTAssertEqual(settings.crop(blackEdges: edges) == nil, !settings.changesFile, goal.rawValue)
            settings.alsoMakeMP4 = true
            XCTAssertEqual(settings.crop(blackEdges: edges), bars, "\(goal.rawValue): one of its files is trimmed")
            settings.includesChanges = true
            XCTAssertTrue(settings.changesFile, goal.rawValue)
            settings.includesChanges = false
        }
        settings.goal = .archive
        XCTAssertEqual(settings.savedSound, .untouched)
        settings.archiveType = .mp4
        XCTAssertFalse(settings.changesFile, "whichever kind of file it is")
        settings.includesChanges = true
        XCTAssertEqual(settings.savedSound, settings.sound)
        settings.goal = .custom
        settings.includesChanges = false
        settings.custom.change(to: .mov)
        settings.custom.codec = .prores
        XCTAssertFalse(settings.changesFile)
        settings.goal = .watch
        XCTAssertEqual(settings.crop(blackEdges: edges), bars)
        XCTAssertNil(settings.crop(blackEdges: nil))
        settings.framing = .hideEdges
        XCTAssertEqual(settings.crop(blackEdges: nil), CropRect(x: 8, y: 0, width: 704, height: 470))
        XCTAssertEqual(settings.crop(blackEdges: edges), CropRect(x: 8, y: 56, width: 704, height: 368))
        settings.framing = .manual
        settings.trim = EdgeTrim(left: 20)
        XCTAssertEqual(settings.crop(blackEdges: edges), CropRect(x: 20, y: 0, width: 700, height: 480), "by hand means by hand")
        settings.framing = .full
        XCTAssertNil(settings.crop(blackEdges: edges))
        XCTAssertEqual(settings.displayRatio(crop: bars), 4.0 / 3.0 * 480 / 368, accuracy: 0.001)
    }

    func testEveryFileAChoiceMakesIsNamed() {
        var settings = RecordingSettings()
        XCTAssertEqual(RecordingGoal.allCases.map(settings.fileTypes), ["MP4", "MP4", "MP4", "MOV + MP4", "MKV + MP4", "MP4"])
        settings.alsoMakeMP4 = false
        XCTAssertEqual(RecordingGoal.allCases.map(settings.fileTypes), ["MP4", "MP4", "MP4", "MOV", "MKV", "MP4"])
        settings.alsoMakeMP4 = true
        settings.archiveType = .mp4
        settings.custom.change(to: .mkv)
        XCTAssertEqual(settings.fileTypes(for: .archive), "MP4", "one MP4 is enough")
        XCTAssertEqual(settings.fileTypes(for: .custom), "MKV")
        let both = SizeEstimate(megabits: 80...80, learned: nil, seconds: 3600) + SizeEstimate(megabits: 8...8, learned: nil, seconds: 3600)
        XCTAssertEqual(both.text, "about 40 GB")
    }

    func testCustomFormatsAreMadeValid() {
        var settings = RecordingSettings()
        settings.goal = .custom
        settings.custom.codec = .prores
        settings.custom.resolution = .hd1080
        XCTAssertEqual(settings.format.resolution, .native)
        settings.custom.codec = .h264Hardware
        XCTAssertTrue(settings.format.useBitrate)
        for codec in Codec.allCases {
            for type in FileType.allCases {
                settings.custom.codec = codec
                settings.custom.change(to: type)
                XCTAssertEqual(settings.format.fileType, type, "the kind of file is what was asked for")
                XCTAssertTrue(settings.format.codec.fileTypes.contains(type))
                if codec.fileTypes.contains(type) { XCTAssertEqual(settings.format.codec, codec) }
            }
        }
        for (type, codec) in [(FileType.mp4, Codec.h264), (.mov, .prores), (.mkv, .ffv1)] {
            settings.archiveType = type
            XCTAssertEqual(settings.format(for: .archive).codec, codec)
        }
    }

    func testSizesRankSensiblyAndReadWell() {
        func middle(_ goal: RecordingGoal) -> Double {
            let range = RecordingSettings().format(for: goal).megabits
            return range.lowerBound + range.upperBound
        }
        let order: [RecordingGoal] = [.share, .watch, .youtube, .edit, .archive]
        XCTAssertEqual(order.sorted { middle($0) < middle($1) }, order)
        XCTAssertEqual(SizeEstimate(megabits: 3...10, learned: nil, seconds: 3600).text, "1.4–4.5 GB")
        XCTAssertEqual(SizeEstimate(megabits: 3...10, learned: 4, seconds: 3600).text, "1.4–2.2 GB")
        XCTAssertEqual(SizeEstimate(megabits: 1...3, learned: nil, seconds: 3600).text, "450 MB–1.4 GB")
        XCTAssertEqual(SizeEstimate(megabits: 8...8, learned: nil, seconds: 3600).hoursOfRoom(freeBytes: 72e9, seconds: 3600), 10, accuracy: 0.01)
        XCTAssertEqual(clockTime(3661.9), "01:01:01")
        XCTAssertEqual(exactSize(2_500_000_000), "2.5 GB")
    }

    func testRecordingsNeverReplaceAFile() {
        func next(_ title: String, taken: [String] = [], stamp: NameStamp = .none) -> (url: URL, isNumbered: Bool) {
            FileNaming.next(in: URL(fileURLWithPath: "/tapes"), name: title, fileExtension: "mp4", stamp: stamp,
                            date: Calendar.current.date(from: DateComponents(year: 2026, month: 3, day: 9, hour: 14, minute: 5))!) { taken.contains($0) }
        }
        func name(_ title: String, taken: [String] = [], stamp: NameStamp = .none) -> String { next(title, taken: taken, stamp: stamp).url.lastPathComponent }
        XCTAssertEqual(name("Christmas 1994"), "Christmas 1994.mp4")
        XCTAssertEqual(name(""), "Tape.mp4")
        XCTAssertEqual(name("../a/b"), "-a-b.mp4")
        XCTAssertEqual(name("A", taken: ["/tapes/A.mp4"]), "A 2.mp4")
        XCTAssertEqual(name("A", taken: ["/tapes/A.mkv", "/tapes/A 2.mov"]), "A 3.mp4")
        XCTAssertFalse(next("A").isNumbered)
        XCTAssertTrue(next("A", taken: ["/tapes/A.mkv"]).isNumbered)
        XCTAssertEqual(name("A", stamp: .date), "A 2026-03-09.mp4")
        XCTAssertEqual(name("A", taken: ["/tapes/A 2026-03-09 14.05.mp4"], stamp: .dateAndTime), "A 2026-03-09 14.05 2.mp4")
    }
}
