import CoreGraphics
import Foundation
import TapeBridgeKit

/// Improves a finished clip: its picture, sound, edges and length. The result is always a new file, and the
/// original is never touched. Runs on the main thread.
final class ClipEditor: ObservableObject {
    enum Step: Equatable {
        case empty, opening, editing
        /// How much is finished from 0 to 1, or nil if that isn't known, and the seconds left once that is clear.
        case saving(fraction: Double?, remaining: Double?)
        case done(URL), failed(String)
    }
    enum Trial: Equatable { case none, making(Double), showing, failed(String) }
    enum Still: Equatable { case none, working, showing, failed(String) }

    @Published private(set) var step = Step.empty
    @Published private(set) var clip: URL?
    @Published private(set) var info: ClipInfo?
    /// Why the last clip couldn't be opened.
    @Published private(set) var problem: String?
    /// Nil until the sound has been measured, or if there is none that can be read.
    @Published private(set) var report: SoundReport?
    @Published private(set) var isListening = false
    @Published private(set) var findings = ClipFindings()
    /// A few pictures from the whole clip, for the timeline.
    @Published private(set) var filmstrip: [CGImage] = []
    @Published private(set) var still = Still.none
    @Published private(set) var trial = Trial.none
    /// How long this Mac needs for one picture with the chosen AI model.
    @Published private(set) var secondsPerPicture: Double?
    /// The sizes the chosen upscaler can make, as multiples of the original.
    @Published private(set) var sizes = [1]
    /// Nil saves beside the original.
    @Published var folder: URL?

    @Published var edit = ClipEdit() { didSet { if edit != oldValue { editChanged(from: oldValue) } } }
    @Published private(set) var upscaler = Upscaler.none
    /// From 0 to 100, for models that come in two versions.
    @Published var strength = 60 { didSet { if strength != oldValue { modelChanged() } } }

    let player = ClipPlayer(), models: ModelStore
    private let stills = StillImprover()
    private var reader: EngineProcess?, listener: EngineProcess?
    private var sampler: ClipSampler?
    private var clipNumber = 0
    private var render: ClipRender? {
        didSet { // a Mac that falls asleep would stop halfway
            if render != nil, awake == nil { awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Saving a movie") }
            if render == nil, let old = awake {
                ProcessInfo.processInfo.endActivity(old)
                awake = nil
            }
        }
    }
    private var awake: NSObjectProtocol?
    private var trialRender: ClipRender?
    private var trialFile: URL?, stillRequest: DispatchWorkItem?

    init(models: ModelStore = ModelStore()) {
        self.models = models
        player.paused = { [weak self] in self?.improveStill() }
    }

    var isSaving: Bool { render != nil }
    var isReady: Bool { step == .editing }
    /// True while a short piece is being compared, rather than a whole new movie.
    var isTrying: Bool { trial == .showing }

    // MARK: Opening

    func open(_ url: URL) {
        guard !isSaving else { return }
        close()
        step = .opening
        var found: ClipInfo?
        reader = run(.inspect(url), event: { if case .clip(let info) = $0 { found = info } }) { [weak self] in
            guard let self else { return }
            self.reader = nil
            guard let found else { return self.refuse("“\(url.lastPathComponent)” can't be read. It may be damaged, or a kind of file TapeBridge doesn't know.") }
            guard !found.isHDR else { return self.refuse("“\(url.lastPathComponent)” is an HDR clip. Changing it here would lose its bright colours, so TapeBridge doesn't.") }
            self.begin(url, found)
        }
    }

    private func refuse(_ reason: String) {
        problem = reason
        step = .empty
    }

    private func begin(_ url: URL, _ info: ClipInfo) {
        clip = url
        self.info = info
        step = .editing
        player.open(url, info: info)
        applyToPlayer()
        sampler = ClipSampler(url, info: info) { [weak self] pictures in
            DispatchQueue.global(qos: .userInitiated).async {
                let findings = ClipFindings(pictures, info: info), strip = pictures.compactMap { $0.thumbnail(height: 96) }
                DispatchQueue.main.async {
                    guard let self, self.clip == url else { return }
                    self.findings = findings
                    self.filmstrip = strip
                }
            }
        }
        if info.soundCodec != nil { listen(to: url) }
    }

    private func listen(to url: URL) {
        isListening = true
        var heard: SoundReport?
        listener = run(.measure(url), event: { if case .sound(let report) = $0 { heard = report } }) { [weak self] in
            guard let self else { return }
            self.listener = nil
            self.isListening = false
            self.report = heard
            // Suggest a change only where there is something to gain.
            if heard?.couldBeBetter == true, !self.edit.changesSound { self.edit.sound = SoundTreatment() }
            self.applyToPlayer()
        }
    }

    func close() {
        clipNumber += 1
        cancelTrial()
        [reader, listener].forEach { $0?.stop() }
        (reader, listener) = (nil, nil)
        sampler?.stop()
        sampler = nil
        stills.rest()
        player.close()
        (clip, info, problem, report, secondsPerPicture, folder) = (nil, nil, nil, nil, nil, nil)
        (findings, filmstrip, isListening, still) = (ClipFindings(), [], false, .none)
        upscaler = .none
        sizes = [1]
        edit = ClipEdit()
        step = .empty
    }

    /// Runs the engine for the clip that is open now. If another one is opened first, nothing more is heard of this.
    private func run(_ command: EngineCommand, event: @escaping (EngineEvent) -> Void, finished: @escaping () -> Void) -> EngineProcess? {
        let clipNumber = clipNumber
        let finishedHere = { [weak self] in if self?.clipNumber == clipNumber { finished() } }
        let engine = try? EngineProcess(command, callbacks: .init(event: event, log: { _ in }, exited: { _ in finishedHere() }))
        if let engine { engine.start() } else { DispatchQueue.main.async(execute: finishedHere) }
        return engine
    }

    // MARK: Changing things

    private func editChanged(from old: ClipEdit) {
        guard info != nil else { return }
        // Only choosing a file format leaves the picture and sound as they were tried.
        var same = old
        same.format = edit.format
        if same != edit { forgetTrial() }
        applyToPlayer()
        if edit.trim != old.trim || edit.enlargement != old.enlargement { modelChanged() }
    }

    private func applyToPlayer() {
        guard let info else { return }
        player.setRange(edit.start()...edit.end(of: info))
        player.setPicture(crop: edit.crop(of: info), look: edit.look, reducesNoise: edit.reducesPictureNoise && upscaler != .apple, changesPicture: edit.changesPicture || upscaler != .none)
        player.setSound(.init(treatment: edit.sound, delayMS: edit.delayMS, report: report))
    }

    /// Moves the start or end, never closer together than leaves something to watch. Nil goes back to the clip's own.
    func setStart(_ seconds: Double?) {
        guard let info else { return }
        edit.from = seconds.map { max(0, min($0, edit.end(of: info) - ClipEdit.shortest)) }.flatMap { $0 < 0.02 ? nil : $0 }
    }
    func setEnd(_ seconds: Double?) {
        guard let info else { return }
        edit.to = seconds.map { min(info.seconds, max($0, edit.start() + ClipEdit.shortest)) }.flatMap { $0 > info.seconds - 0.02 ? nil : $0 }
    }

    // MARK: Upscaling

    func choose(_ new: Upscaler) {
        guard new != upscaler, let info else { return }
        upscaler = new
        let fits = { (size: Int) in max(info.width, info.height) * size <= 4096 }
        switch new {
        case .none: sizes = [1]
        case .plain: sizes = [2, 4].filter(fits)
        case .apple: sizes = [AppleModels.enlargement]
        case .model(let id):
            let scale = models.model(id)?.scale ?? 2
            sizes = (1...scale).filter { scale % $0 == 0 && fits($0) }
        }
        edit.enlargement = sizes.contains(2) ? 2 : sizes.last ?? 1
        forgetTrial()
        applyToPlayer()
        modelChanged()
    }

    /// Why this upscaler can't be used on this clip, or nil if it can.
    func obstacle(to upscaler: Upscaler) -> String? {
        guard let info else { return nil }
        let crop = edit.crop(of: info), width = crop?.width ?? info.width, height = crop?.height ?? info.height
        switch upscaler {
        case .none: return nil
        case .plain: return max(info.width, info.height) * 2 > 4096 ? "This clip is already as large as it can be." : nil
        case .apple:
            if !AppleModels.isAvailable { return "Needs a Mac with Apple silicon and macOS 26 or later." }
            return AppleModels.accepts(width: width, height: height) ? nil : "Only for clips the size of a tape, up to 1024 × 576."
        case .model: return width * height <= NetworkModel.mostPixels ? nil : "This clip is already sharper than AI models are made for. They work up to 1280 × 720."
        }
    }

    private var recipe: ModelRecipe? {
        guard upscaler.usesAI, obstacle(to: upscaler) == nil, let info else { return nil }
        let crop = edit.crop(of: info), width = crop?.width ?? info.width, height = crop?.height ?? info.height
        var model: ModelStore.Model?
        if case .model(let id) = upscaler {
            model = models.model(id)
            guard let model, models.state(of: model) == .ready else { return nil }
        }
        return ModelRecipe(upscaler: upscaler, model: model, strength: Double(strength) / 100, width: width, height: height, enlargement: edit.enlargement)
    }

    private func modelChanged() {
        forgetTrial()
        secondsPerPicture = nil
        player.forgetImproved()
        if !upscaler.usesAI { stills.rest() }
        improveStill()
    }

    /// Waits a moment, because a slider may still be moving or someone may be looking for the right picture.
    private func improveStill() {
        cancelStill()
        guard recipe != nil, player.still != nil else { return }
        let request = DispatchWorkItem { [weak self] in self?.improveStillNow() }
        stillRequest = request
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: request)
    }

    private func cancelStill() {
        stillRequest?.cancel()
        stills.cancel()
        still = .none
    }

    private func improveStillNow() {
        guard let recipe, let picture = player.still, let info, trialRender == nil, render == nil else { return }
        still = .working
        stills.improve(picture, crop: edit.crop(of: info), with: recipe) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let result):
                self.secondsPerPicture = result.secondsPerPicture
                self.player.showImproved(result.picture, of: picture)
                self.still = .showing
            case .failure(let error): self.still = .failed(error.localizedDescription)
            }
        }
    }

    // MARK: Trying a few seconds

    /// False for the moment it takes to learn how fast a newly chosen model is, because that decides how much to try.
    var canTry: Bool { canSave && !(still == .working && secondsPerPicture == nil) }

    /// Short enough to be ready within about a minute.
    var trialSeconds: Int {
        guard let info, let secondsPerPicture else { return 5 }
        return max(1, min(5, Int(60 / (secondsPerPicture * info.rate.value))))
    }

    /// Makes a few seconds exactly as they would be saved, then plays them beside the original.
    func tryIt() {
        guard canTry, let clip, let info, let file = temporaryFile() else { return }
        forgetTrial()
        player.pause()
        cancelStill()
        let length = Double(trialSeconds), end = edit.end(of: info)
        let from = max(edit.start(), min(player.clock.position, end - length)), to = min(end, from + length)
        var part = edit
        (part.from, part.to, part.format) = (from, to, .mp4)
        trial = .making(0)
        trialFile = file
        trialRender = try? ClipRender(clip, info: info, edit: part, report: report, to: file, priority: .userInitiated, model: recipe?.make,
                                      progress: { [weak self] in self?.trial = .making(min(1, $0 / (to - from))) }) { [weak self] problem in
            guard let self else { return }
            self.trialRender = nil
            if let problem { return self.trial = .failed(problem.localizedDescription) }
            self.trial = .showing
            self.player.show(.init(file: file, from: from, to: to))
            self.player.play()
        }
        if trialRender == nil { trial = .failed(ClipRender.Problem.notSaved.localizedDescription) }
    }

    /// Goes back to the preview that follows every change.
    func forgetTrial() {
        guard trial != .none || player.trial != nil else { return }
        cancelTrial()
    }

    private func cancelTrial() {
        trialRender?.cancel()
        trialRender = nil
        player.show(nil)
        if let trialFile { try? FileManager.default.removeItem(at: trialFile) }
        trialFile = nil
        trial = .none
    }

    private func temporaryFile() -> URL? { FileManager.default.temporaryDirectory.appendingPathComponent("tapebridge-\(UUID().uuidString).mp4") }

    // MARK: Saving

    var canSave: Bool {
        guard isReady, trialRender == nil else { return false }
        if upscaler.usesAI && recipe == nil { return false }
        return edit.changesSound || edit.changesPicture || edit.changesLength || upscaler != .none || edit.format == .editing
    }

    var newFile: URL? {
        guard let clip else { return nil }
        let place = folder ?? clip.deletingLastPathComponent()
        let isUsable = FileManager.default.isWritableFile(atPath: place.path)
        return FileNaming.next(in: isUsable ? place : RecordingFolder(RecordingSettings()).url, name: "\(clip.deletingPathExtension().lastPathComponent) (improved)", fileExtension: edit.format.fileExtension).url
    }

    /// Seconds, or nil if it isn't known yet. Only AI takes long enough to need this.
    var estimatedSeconds: Double? {
        guard upscaler.usesAI, let info, let secondsPerPicture else { return nil }
        return (edit.end(of: info) - edit.start()) * info.rate.value * (secondsPerPicture + 0.004)
    }

    func save() {
        guard canSave, let clip, let info, let newFile else { return }
        forgetTrial()
        player.pause()
        cancelStill()
        let recipe = recipe
        stills.rest()
        let length = edit.end(of: info) - edit.start(), start = Date()
        step = .saving(fraction: nil, remaining: nil)
        try? FileManager.default.createDirectory(at: newFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        render = try? ClipRender(clip, info: info, edit: edit, report: report, to: newFile, priority: .utility, model: recipe?.make, progress: { [weak self] seconds in
            guard let self, self.isSaving else { return }
            let fraction = min(1, seconds / length), spent = Date().timeIntervalSince(start)
            self.step = .saving(fraction: fraction, remaining: fraction > 0.01 && spent > 10 ? spent / fraction * (1 - fraction) : nil)
        }) { [weak self] problem in
            guard let self else { return }
            self.render = nil
            self.step = problem.map { .failed($0.localizedDescription) } ?? .done(newFile)
        }
        if render == nil { step = .failed(ClipRender.Problem.notSaved.localizedDescription) }
    }

    /// Stops saving. The unfinished file is removed.
    func cancelSaving() {
        render?.cancel()
        render = nil
        step = .editing
        improveStill()
    }

    /// Back to the same clip with the same changes.
    func continueEditing() {
        forgetTrial()
        step = .editing
        improveStill()
    }

    /// Plays the whole new movie beside the original.
    func compareResult() {
        guard case .done(let file) = step, let info else { return }
        player.show(.init(file: file, from: edit.start(), to: edit.end(of: info)))
        player.play()
    }
}
