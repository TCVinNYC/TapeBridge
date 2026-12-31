import AVFoundation
import Combine
import TapeBridgeKit

/// Changes many times a second, so it lives apart from everything else and only the picture redraws.
final class PreviewModel: ObservableObject { @Published fileprivate(set) var picture: LivePicture? }

/// Connects to a source, shows it, records it and starts over. Everything here runs on the main thread.
///
///     waiting ─ connecting ─ live ─ starting ─ recording ─ saving ─ connecting …
///                    └─ paused ─┘
///
/// The adapter belongs to one engine process at a time, so recording ends the preview process first.
final class CaptureController: ObservableObject {
    enum Phase { case waiting, connecting, paused, live, starting, recording, saving }

    @Published private(set) var phase = Phase.waiting
    @Published private(set) var devices = ConnectedDevices()
    @Published private(set) var source: VideoSource?
    @Published private(set) var choice: SourceChoice
    @Published private(set) var settings: RecordingSettings
    @Published private(set) var tapeName: String
    /// Empty for automatic, "none" for no sound. Only used by devices that work through macOS.
    @Published private(set) var microphoneID = ""
    @Published private(set) var isListening = false
    @Published private(set) var findings = SignalMonitor.Findings()
    /// The black around the picture, once it is certain.
    @Published private(set) var blackEdges: EdgeTrim?
    @Published private(set) var recordedSeconds = 0.0
    /// How long the recording was when something last played.
    private var playedSeconds = 0.0
    @Published private(set) var recordedBytes = 0.0
    @Published private(set) var freeBytes: Double?
    /// Something that needs attention.
    @Published private(set) var message: String?
    /// Why there is no picture, while reconnecting.
    @Published private(set) var connectionNote: String?
    @Published private(set) var saved: SavedMovie?
    let preview = PreviewModel(), meters = MeterModel()
    var readyToQuit: () -> Void = {}

    private struct ActiveRecording {
        let url: URL
        let crop: CropRect?
        var ending: RecordingEnding?
        var sound: SoundReport?
        var savedFrames: Int?
    }

    private let preferences: Preferences
    private let simulatedScene: Int, tapeEndSeconds: Double
    private let liveSound = LiveSound()
    /// Makes the MP4 beside a master once the recording is done. Quitting waits for it.
    private(set) lazy var jobs = JobQueue { [weak self] in self?.note($0) }
    private var engine: EngineProcess?
    private var whenEngineExits: (() -> Void)?
    private(set) var macVideo: MacVideoSource?
    private var recording: ActiveRecording?
    private var monitor = SignalMonitor(), edgeDetector = EdgeDetector(), lastLook = Date.distantPast
    private var failure: EngineFailure?, previewEnding: EndReason?
    private var retries = 0, retryAt = Date.distantPast
    private var isPaused = false, isQuitting = false, hasSwitchedTVSystem = false
    private var clock: Timer?
    private var awake: NSObjectProtocol?
    private(set) var log: [String] = []

    init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        preferences = Preferences(environment: environment)
        settings = preferences.settings
        tapeName = preferences.tapeName
        // For development: start with a pretend tape instead of hardware.
        let scene = environment["TAPEBRIDGE_SIMULATE"].flatMap { Int($0) }
        simulatedScene = scene.map { max(1, min(4, $0)) } ?? 1
        tapeEndSeconds = environment["TAPEBRIDGE_TAPE_END_SECONDS"].flatMap { Double($0) } ?? Double(StopRule.tapeEndMinutes * 60)
        choice = scene == nil ? preferences.sourceChoice : .simulated
        jobs.becameIdle = { [weak self] in self?.finishQuittingIfReady() }
    }

    func begin() {
        guard clock == nil else { return }
        // A webcam or phone picked last time isn't switched on again without being asked for.
        if case .macDevice = choice, !MacVideoSource.cameras().contains(where: { .macDevice(id: $0.uniqueID) == choice && MacVideoSource.isCaptureStick($0) }) { choice = .automatic }
        refresh()
        let clock = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.everySecond() }
        RunLoop.main.add(clock, forMode: .common) // keeps going while a menu is open
        self.clock = clock
    }

    private func everySecond() {
        refresh()
        if let macVideo { followMacVideo(macVideo) }
        if phase == .recording, settings.stop != .manual, monitor.idleSeconds(at: Date()) >= tapeEndSeconds { stopRecordingAtTapeEnd() }
    }
}

// MARK: - What the interface shows

extension CaptureController {
    /// True from pressing Record until the movie is saved. Nothing can be changed meanwhile.
    var isBusy: Bool { [.starting, .recording, .saving].contains(phase) }
    var canRecord: Bool { phase == .live && whenEngineExits == nil }
    var usesMacDevice: Bool { if case .macDevice = source { return true } else { return false } }
    var crop: CropRect? { usesMacDevice ? nil : isBusy ? recording?.crop : settings.crop(blackEdges: blackEdges ?? preferences.learnedEdges) }
    var folder: RecordingFolder { RecordingFolder(settings) }
    /// The file the next recording becomes, or the one being recorded.
    var movieURL: URL { recording?.url ?? nextName.url }
    /// True when the tape's name is already used in this folder, so the new file gets a number.
    var isNameTaken: Bool { recording == nil && nextName.isNumbered }
    private var nextName: (url: URL, isNumbered: Bool) {
        FileNaming.next(in: folder.url, name: tapeName, fileExtension: usesMacDevice ? "mov" : settings.format.fileType.rawValue, stamp: settings.nameStamp)
    }

    /// Sizes are for the chosen length, or for an hour when there isn't one.
    private var estimateSeconds: Double { if case .after(let minutes) = settings.stop { return Double(minutes * 60) } else { return 3600 } }
    func estimate(for goal: RecordingGoal) -> SizeEstimate {
        let format = settings.format(for: goal)
        let movie = SizeEstimate(megabits: format.megabits, learned: goal == .custom ? nil : preferences.measuredRate(for: goal, as: format.fileType), seconds: estimateSeconds)
        // The MP4 beside a master is the same kind of file as Watch and keep.
        return settings.makesMP4Copy(for: goal) ? movie + estimate(for: .watch) : movie
    }
    var hoursOfRoom: Double? { freeBytes.map { estimate(for: settings.goal).hoursOfRoom(freeBytes: $0, seconds: estimateSeconds) } }
    var isShortOfRoom: Bool { hoursOfRoom.map { $0 < estimateSeconds / 3600 } ?? false }

    func dismissMessage() { message = nil }
    func dismissSaved() { saved = nil }
}

// MARK: - Changing things. Ignored while recording.

extension CaptureController {
    func update(_ change: (inout RecordingSettings) -> Void) {
        guard !isBusy else { return }
        let old = settings
        change(&settings)
        guard settings != old else { return }
        if settings.tvSystem != .automatic { settings.pal = settings.tvSystem == .pal }
        if settings.tvSystem != old.tvSystem { hasSwitchedTVSystem = false }
        preferences.settings = settings
        if settings.folder != old.folder { freeBytes = folder.freeBytes }
        if settings.cleansPicture != old.cleansPicture { engine?.previewNoise(settings.cleansPicture) }
        if (settings.pal != old.pal || settings.svideo != old.svideo) && !usesMacDevice { reconnect() }
    }

    func rename(_ name: String) {
        guard !isBusy else { return }
        tapeName = name
        preferences.tapeName = name
    }

    func choose(_ new: SourceChoice) {
        guard !isBusy, new != choice else { return }
        choice = new
        if new != .simulated { preferences.sourceChoice = new }
        reconnect()
    }

    func chooseMicrophone(_ id: String) {
        guard !isBusy, id != microphoneID else { return }
        microphoneID = id
        if usesMacDevice { reconnect() }
    }

    /// Only affects what comes out of the Mac's speakers, so it works during a recording too.
    func setListening(_ listening: Bool) {
        isListening = listening
        liveSound.setPlaying(listening)
    }
}

// MARK: - Connecting

extension CaptureController {
    private func refresh() {
        var found = devices
        if !isBusy, found.refresh() {
            retries = 0
            retryAt = .distantPast
            hasSwitchedTVSystem = false
        }
        // Even storing the same thing again would redraw everything, including a menu someone has open.
        if found != devices { devices = found }
        let free = folder.freeBytes
        if free.map({ abs($0 - (freeBytes ?? 0)) > 50_000_000 }) ?? (freeBytes != nil) { freeBytes = free }
        guard [.waiting, .connecting, .paused].contains(phase), engine == nil, macVideo == nil else { return }
        let wanted = devices.source(for: choice)
        if wanted != source { source = wanted }
        guard let source else {
            if phase != .waiting { phase = .waiting }
            if connectionNote != nil { connectionNote = nil }
            if preview.picture != nil { preview.picture = nil }
            return
        }
        if isPaused { phase = .paused } else if Date() >= retryAt { open(source) }
    }

    private func open(_ source: VideoSource) {
        phase = .connecting
        resetSignal()
        if case .macDevice(let device) = source { return openMacDevice(device) }
        log = []
        startEngine(.preview(from: engineSource, settings: settings), isRecording: false)
    }

    func reconnect() {
        guard !isBusy, clock != nil else { return }
        isPaused = false
        retries = 0
        retryAt = .distantPast
        message = nil
        connectionNote = nil
        preview.picture = nil
        closeMacDevice()
        phase = .connecting
        afterEngineExits { [weak self] in self?.refresh() }
    }

    func togglePause() {
        if phase == .paused { return reconnect() }
        guard phase == .live || phase == .connecting else { return }
        isPaused = true
        closeMacDevice()
        afterEngineExits { [weak self] in self?.phase = .paused }
    }

    /// Waits longer after each failure, up to 15 seconds.
    private func retrySoon(because reason: String) {
        retries = min(4, retries + 1)
        retryAt = Date().addingTimeInterval(min(15, pow(2, Double(retries))))
        connectionNote = reason
        phase = .connecting
    }

    private func connected() {
        phase = .live
        retries = 0
        connectionNote = nil
    }

    private func resetSignal() {
        monitor = SignalMonitor()
        edgeDetector = EdgeDetector()
        blackEdges = nil
        findings = .init()
        meters.levels = .init()
    }
}

// MARK: - The capture engine

extension CaptureController {
    private var engineSource: EngineCommand.Source {
        if case .adapter(let device) = source { return .adapter(key: device.key) }
        return .simulated(scene: simulatedScene)
    }

    private func startEngine(_ command: EngineCommand, isRecording: Bool) {
        failure = nil
        previewEnding = nil
        let callbacks = EngineProcess.Callbacks(
            event: { [weak self] in self?.handle($0, whileRecording: isRecording) },
            log: { [weak self] in self?.note($0) },
            picture: { [weak self] in self?.show($0) },
            exited: { [weak self] in self?.engineExited(succeeded: $0, wasRecording: isRecording) })
        do {
            let engine = try EngineProcess(command, frameHeight: settings.frameHeight, liveSound: liveSound, callbacks: callbacks)
            self.engine = engine
            engine.start()
            if settings.cleansPicture { engine.previewNoise(true) }
        } catch {
            note(error.localizedDescription)
            engineExited(succeeded: false, wasRecording: isRecording)
        }
    }

    /// Only one thing can be waiting; a newer request replaces an older one.
    private func afterEngineExits(_ next: @escaping () -> Void) {
        guard let engine else { return next() }
        whenEngineExits = next
        engine.stop()
    }

    private func engineExited(succeeded: Bool, wasRecording: Bool) {
        engine = nil
        meters.levels = .init()
        if wasRecording { recordingEnded(complete: succeeded) }
        if isQuitting { return finishQuittingIfReady() }
        if let next = whenEngineExits {
            whenEngineExits = nil
            next()
        } else if wasRecording {
            phase = .connecting
            refresh()
        } else {
            retrySoon(because: failure?.explanation ?? (previewEnding == .noPicture ? "The adapter stopped sending pictures." : "Lost the connection to the adapter."))
        }
    }

    /// `whileRecording` says which run the event came from: the preview is still ending when a recording begins.
    private func handle(_ event: EngineEvent, whileRecording: Bool) {
        switch event {
        case .metrics(let metrics): follow(metrics)
        case .ended(let reason):
            guard whileRecording else { return previewEnding = reason }
            if recording?.ending == nil { recording?.ending = .engine(reason) }
            phase = .saving
        case .sound(let report): recording?.sound = report
        case .saved(let frames): recording?.savedFrames = frames
        case .failed(let failure): self.failure = failure
        case .clip, .pictures, .progress: break // only about finished movies
        }
    }

    private func follow(_ metrics: CaptureMetrics) {
        guard whenEngineExits == nil, phase != .saving else { return }
        if metrics.frames > 0 {
            if phase == .connecting { connected() }
            if phase == .starting { phase = .recording }
        }
        if case .adapter = source, !isBusy, settings.tvSystem == .automatic, !hasSwitchedTVSystem, metrics.looksLikeOtherSystem(pal: settings.pal) {
            hasSwitchedTVSystem = true
            return update { $0.pal.toggle() }
        }
        let sides = SoundSides(onlySide: findings.onlySide, differenceDB: metrics.differenceDB, correlation: metrics.correlation)
        let plan = settings.heardSound.plan(automaticGainDB: metrics.gainDB, sides: sides)
        monitor.observe(metrics, savedGainDB: plan?.gainDB, at: Date())
        meters.levels = monitor.levels
        publishFindings()
        liveSound.follow(plan)
        if phase == .recording {
            recordedSeconds = metrics.seconds(pal: settings.pal)
            if monitor.idleSeconds(at: Date()) == 0 { playedSeconds = recordedSeconds }
            let soundRate = settings.format.codec.isMaster ? 1536 : settings.format.audioKbps
            recordedBytes = Double(metrics.videoBytes) + recordedSeconds * Double(soundRate) * 125
        }
    }

    private func show(_ picture: LivePicture) {
        guard whenEngineExits == nil else { return }
        preview.picture = picture
        guard Date().timeIntervalSince(lastLook) >= 0.5 else { return }
        lastLook = Date()
        monitor.observe(picture.frame, at: lastLook)
        publishFindings()
        guard phase == .live else { return }
        edgeDetector.observe(picture.frame)
        guard edgeDetector.stable != blackEdges else { return }
        blackEdges = edgeDetector.stable
        if let blackEdges, blackEdges.isOnlyStrips, source != .simulated { preferences.learnedEdges = blackEdges }
    }

    private func publishFindings() { if monitor.findings != findings { findings = monitor.findings } }

    private func note(_ line: String) {
        log.append(line)
        if log.count > 400 { log.removeFirst(100) }
    }
}

// MARK: - Recording

extension CaptureController {
    func startRecording() {
        guard canRecord else { return }
        guard usesMacDevice || EngineProcess.isInstalled else { return message = "This copy of TapeBridge is incomplete. Download it again." }
        do { try folder.create() } catch { return message = "Can't save in \(folder.displayName). \(error.localizedDescription)" }
        freeBytes = folder.freeBytes
        guard freeBytes ?? .infinity > RecordingFolder.leastFreeBytes else { return message = "This disk is almost full. Free up some space or save somewhere else." }

        recording = ActiveRecording(url: movieURL, crop: crop)
        saved = nil
        message = nil
        recordedSeconds = 0
        playedSeconds = 0
        recordedBytes = 0
        monitor = SignalMonitor() // a pause before recording doesn't count towards the end of the tape
        phase = .starting
        awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Recording a tape")
        if let macVideo { startMacRecording(macVideo) } else {
            afterEngineExits { [weak self] in
                guard let self, let recording = self.recording else { return }
                self.startEngine(.record(to: recording.url, from: self.engineSource, settings: self.settings, crop: recording.crop), isRecording: true)
            }
        }
    }

    func stopRecording() {
        guard phase == .recording else { return }
        phase = .saving
        if recording?.ending == nil { recording?.ending = .stopped }
        if let macVideo { macVideo.stopRecording() } else { engine?.stop() }
    }

    /// Nothing has played for minutes, so most of those are left out of the movie.
    private func stopRecordingAtTapeEnd() {
        recording?.ending = .tapeEnded
        phase = .saving
        engine?.stop(keeping: StopRule.keptSeconds(played: playedSeconds))
    }

    /// `complete` is false if anything went wrong, even if a movie was saved.
    private func recordingEnded(complete: Bool) {
        if let awake { ProcessInfo.processInfo.endActivity(awake) }
        awake = nil
        guard let recording else { return }
        self.recording = nil
        guard let bytes = (try? FileManager.default.attributesOfItem(atPath: recording.url.path))?[.size] as? Double else {
            return explainMissingMovie()
        }
        let seconds = recording.savedFrames.map { CaptureMetrics.seconds(frames: $0, pal: settings.pal) } ?? recordedSeconds
        let (note, endedEarly) = RecordingEnding.explain(recording.ending, complete: complete)
        var movie = SavedMovie(url: recording.url, seconds: seconds, bytes: bytes, sound: recording.sound?.summary(after: settings.savedSound), note: note, endedEarly: endedEarly)
        if !usesMacDevice {
            // After a minute or so, real tapes predict size better than any table.
            if source != .simulated, settings.goal != .custom, seconds > 60 { preferences.setMeasuredRate(bytes * 8 / seconds / 1_000_000, for: settings.goal, as: settings.format.fileType) }
            if settings.makesMP4Copy, !isQuitting { movie.copy = .inProgress }
        }
        saved = movie
        if movie.copy == .inProgress { makeCopy(of: recording) }
    }

    private func explainMissingMovie() {
        guard failure == .notSaved || failure == nil else { return message = "The recording didn't start. \(failure?.explanation ?? "")" }
        message = "The movie couldn't be put together. What was captured is still in \(folder.displayName), in separate picture and sound files."
    }

    private func makeCopy(of recording: ActiveRecording) {
        let copy = recording.url.deletingPathExtension().appendingPathExtension("mp4")
        jobs.add(.init(command: .copy(recording.url, to: copy, settings: settings, crop: recording.crop, report: recording.sound)) { [weak self] succeeded in
            guard let self else { return }
            if self.saved?.url == recording.url { self.saved?.copy = succeeded ? .done(copy) : .failed }
        })
    }
}

// MARK: - Devices that work through macOS

extension CaptureController {
    private func openMacDevice(_ device: AVCaptureDevice) {
        let video = MacVideoSource()
        macVideo = video
        let microphone = microphoneID == "none" ? nil
            : MacVideoSource.microphones().first { $0.uniqueID == microphoneID } ?? MacVideoSource.matchingMicrophone(for: device)
        video.start(video: device, audio: microphone) { [weak self] result in
            guard let self, self.macVideo === video else { return video.stop() }
            switch result {
            case .success: self.connected()
            case .failure(let failure):
                self.closeMacDevice()
                self.isPaused = true
                self.phase = .paused
                self.message = failure.message
            }
        }
    }

    private func closeMacDevice() {
        macVideo?.stop()
        macVideo = nil
    }

    private func followMacVideo(_ video: MacVideoSource) {
        var levels = SoundLevels()
        levels.left = max(-60, video.levels.first ?? -60)
        levels.right = max(-60, video.levels.dropFirst().first ?? levels.left)
        meters.levels = levels
        if phase == .recording {
            recordedSeconds = video.recordedSeconds
            recordedBytes = video.recordedBytes
        } else if phase == .live, !video.session.isRunning {
            closeMacDevice()
            retrySoon(because: "The video device was disconnected.")
        }
    }

    private func startMacRecording(_ video: MacVideoSource) {
        guard let recording else { return }
        var limit: TimeInterval?
        if case .after(let minutes) = settings.stop { limit = Double(minutes * 60) }
        phase = .recording
        video.startRecording(to: recording.url, limit: limit) { [weak self] problem in
            guard let self else { return }
            if let problem { self.note(problem) }
            self.recordedSeconds = max(self.recordedSeconds, video.recordedSeconds)
            if self.recording?.ending == nil { self.recording?.ending = .engine(problem == nil ? .timeLimit : .encoderFailed) }
            self.recordingEnded(complete: problem == nil)
            self.phase = .live
            self.finishQuittingIfReady()
        }
    }
}

// MARK: - Quitting

extension CaptureController {
    /// True if the app can quit now. Otherwise `readyToQuit` is called once the recording is saved.
    func prepareToQuit() -> Bool {
        clock?.invalidate()
        isQuitting = true
        whenEngineExits = nil
        if phase == .recording { stopRecording() } else if phase != .saving { engine?.stop() }
        return isReadyToQuit
    }

    private var isReadyToQuit: Bool { engine == nil && jobs.isIdle && !(macVideo != nil && isBusy) }
    private func finishQuittingIfReady() { if isQuitting && isReadyToQuit { readyToQuit() } }
}
