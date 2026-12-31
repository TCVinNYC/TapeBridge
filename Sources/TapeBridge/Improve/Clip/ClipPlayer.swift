import Foundation
import QuartzCore
import TapeBridgeKit

/// The moment on screen. Apart from everything else, because it changes with every picture.
final class PlaybackClock: ObservableObject { @Published fileprivate(set) var position = 0.0 }

/// Plays a clip of any kind the engine can read: as it is, as it will be, or both side by side.
/// Runs on the main thread.
final class ClipPlayer: ObservableObject {
    enum Version { case before, after }

    /// A finished piece of the new movie, to compare with the original.
    struct Trial: Equatable {
        let file: URL
        /// The moments of the original it covers.
        let from: Double, to: Double
    }

    @Published private(set) var isPlaying = false
    /// Which version is heard.
    @Published var hearing = Version.after { didSet { if hearing != oldValue { reloadSound() } } }
    @Published var isMuted = false { didSet { sound.volume = isMuted ? 0 : 1 } }
    @Published private(set) var trial: Trial?
    let picture = ComparisonPicture(), clock = PlaybackClock(), meters = MeterModel()

    /// The sound's changes, and what they are worked out from.
    struct SoundSettings: Equatable {
        var treatment = SoundTreatment.untouched, delayMS = 0
        var report: SoundReport?

        // `report` comes from measuring the clip, so its volume change is the one automatic sound would make.
        /// Volume and channels can follow a slider while playing. These two need the engine.
        fileprivate var needsEngine: Bool { report != nil && (treatment.reducesNoise || treatment.mode == .even) }
        fileprivate var plan: SoundPlan? { needsEngine ? nil : report.flatMap { treatment.plan(automaticGainDB: $0.gainDB, sides: $0.sides) } }
    }
    private var soundSettings = SoundSettings()
    private var crop: CropRect?, look = Look(), changesPicture = false, reducesNoise = false
    /// Shows the whole picture, so that what is cut off can be marked on it.
    var showsCutEdges = false { didSet { if showsCutEdges != oldValue { showCurrent() } } }
    /// The picture on screen after an AI model, until another one is shown.
    private var improved: CVPixelBuffer?

    private var clip: URL?, info: ClipInfo?
    private var range = 0.0...0.0
    private let sound = ClipSound()
    /// The second one brings the other version: a finished piece, or the clip with its noise reduced.
    private var feed: PictureFeed?, otherFeed: PictureFeed?
    private var feedStart = 0.0, nextIndex = 0
    private var current: CVPixelBuffer?, other: CVPixelBuffer?
    private var isSeeking = false, wantedSeek: Double?, isSoundReady = false
    private var hostStart = (time: 0.0, position: 0.0)
    private var timer: Timer?, soundReload: DispatchWorkItem?

    /// Called with each picture that stays on screen, so it can be improved or measured.
    var paused: () -> Void = {}

    init() { sound.needsRestart = { [weak self] in self?.reloadSound() } }

    // MARK: What to play

    func open(_ clip: URL, info: ClipInfo) {
        close()
        self.clip = clip
        self.info = info
        range = 0...info.seconds
        seek(to: 0)
    }

    func close() {
        pause()
        [feed, otherFeed].forEach { $0?.stop() }
        (feed, otherFeed, clip, info, trial, current, other, improved, wantedSeek) = (nil, nil, nil, nil, nil, nil, nil, nil, nil)
        isSeeking = false
        sound.stop()
        picture.show(nil)
        clock.position = 0
        meters.levels = .init()
    }

    /// The part that plays, over and over.
    func setRange(_ new: ClosedRange<Double>) {
        guard new != range else { return }
        range = new
        if !range.contains(clock.position) { seek(to: clock.position < new.lowerBound ? new.lowerBound : new.upperBound) }
    }

    /// Changes only what is shown. `changesPicture` says whether there is anything to compare.
    func setPicture(crop: CropRect?, look: Look, reducesNoise: Bool, changesPicture: Bool) {
        if crop != self.crop { improved = nil }
        let needsOtherPictures = reducesNoise != self.reducesNoise && trial == nil && clip != nil
        (self.crop, self.look, self.reducesNoise, self.changesPicture) = (crop, look, reducesNoise, changesPicture)
        if needsOtherPictures {
            (other, improved) = (nil, nil)
            seek(to: clock.position)
        }
        showCurrent()
    }

    func setSound(_ new: SoundSettings) {
        let old = soundSettings
        guard new != old else { return }
        soundSettings = new
        followSound()
        guard hearing == .after, trial == nil, new.delayMS != old.delayMS || new.needsEngine || old.needsEngine else { return }
        // Not for every step of a slider that is still moving.
        soundReload?.cancel()
        let reload = DispatchWorkItem { [weak self] in self?.reloadSound() }
        soundReload = reload
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: reload)
    }

    /// Shows a finished piece beside the original until something is changed. Nil goes back to the preview.
    func show(_ new: Trial?) {
        guard new != trial else { return }
        trial = new
        other = nil
        sound.stop()
        isSoundReady = false
        seek(to: new?.from ?? clock.position)
    }

    // MARK: The picture on screen

    /// The picture on screen while paused, uncropped and in its own colours, with its noise reduced if that was chosen.
    var still: CVPixelBuffer? { isPlaying || isSeeking || trial != nil ? nil : other ?? current }
    func showImproved(_ picture: CVPixelBuffer?, of still: CVPixelBuffer) {
        guard still === self.still else { return }
        improved = picture
        showCurrent()
    }
    func forgetImproved() {
        improved = nil
        showCurrent()
    }

    private func showCurrent() {
        guard let current, let info else { return picture.show(nil) }
        // Large clips arrive smaller, to fit a screen.
        let scale = Double(current.size.width) / Double(info.width)
        let area = showsCutEdges && trial == nil ? nil : crop.map { CropRect(x: Int((Double($0.x) * scale).rounded()), y: Int((Double($0.y) * scale).rounded()),
                                       width: Int((Double($0.width) * scale).rounded()), height: Int((Double($0.height) * scale).rounded())) }
        let before = ComparisonPicture.Version(current, crop: area)
        if trial != nil { return picture.show(before, after: other.map { .init($0) } ?? before) }
        guard changesPicture else { return picture.show(before) }
        // An improved picture is already cropped, so it can't show what was cut off.
        if let improved, !showsCutEdges { return picture.show(before, after: .init(improved, look: look)) }
        picture.show(before, after: .init(other ?? current, crop: area, look: look))
    }

    // MARK: Moving

    private var end: Double { trial?.to ?? range.upperBound }
    private var beginning: Double { trial?.from ?? range.lowerBound }
    /// How far apart two pictures are. Interlaced clips move by whole pictures, not halves.
    private var step: Double { info.map { ($0.isInterlaced ? 2 : 1) / $0.rate.value } ?? 0.04 }

    func seek(to seconds: Double) {
        let wanted = min(max(beginning, seconds), max(beginning, end - step))
        wantedSeek = wanted
        clock.position = wanted // the picture follows as soon as it can
        if !isSeeking { beginSeek() }
    }

    func stepPicture(_ direction: Int) {
        pause()
        if direction > 0, !isSeeking, let next = takeNext() {
            show(next.0, next.1)
            isSoundReady = false
            paused()
        } else { seek(to: clock.position + Double(direction) * step) }
    }

    private func beginSeek() {
        guard let wanted = wantedSeek, let clip else { return }
        wantedSeek = nil
        isSeeking = true
        sound.pause()
        isSoundReady = false
        [feed, otherFeed].forEach { $0?.stop() }
        feedStart = (wanted / step).rounded() * step
        nextIndex = 0
        // A little early, so that rounding can't skip the very picture that was asked for.
        func start(_ file: URL, at moment: Double, reducingNoise: Bool = false) -> PictureFeed? {
            try? PictureFeed(.pictures(of: file, from: max(0, moment - step * 0.3), reducingNoise: reducingNoise))
        }
        feed = start(clip, at: feedStart)
        otherFeed = trial.map { start($0.file, at: feedStart - $0.from) } ?? (reducesNoise ? start(clip, at: feedStart, reducingNoise: true) : nil)
        var missing = otherFeed == nil ? 1 : 2
        let arrived = { [weak self] in
            missing -= 1
            if missing == 0 { self?.finishSeek() }
        }
        otherFeed?.ready = arrived
        if let feed { feed.ready = arrived } else { isSeeking = false }
    }

    private func finishSeek() {
        isSeeking = false
        if let first = takeNext() { show(first.0, first.1) }
        if wantedSeek != nil { return beginSeek() }
        if isPlaying { startSound() } else { paused() }
    }

    /// The next picture of each version, once both have arrived, so that they always show the same moment.
    private func takeNext() -> (CVPixelBuffer, CVPixelBuffer?)? {
        guard let feed, otherFeed.map({ $0.hasPicture || $0.hasEnded }) ?? true, feed.hasPicture, let next = feed.take() else { return nil }
        return (next, otherFeed?.take())
    }

    private func show(_ picture: CVPixelBuffer, _ other: CVPixelBuffer?) {
        current = picture
        if let other { self.other = other }
        improved = nil
        // While someone drags quickly, pictures from along the way are shown, but the playhead stays with the pointer.
        clock.position = wantedSeek ?? feedStart + Double(nextIndex) / (info?.rate.value ?? 25)
        nextIndex += 1
        showCurrent()
    }

    // MARK: Playing

    func togglePlaying() { isPlaying ? pause() : play() }

    func play() {
        guard !isPlaying, clip != nil else { return }
        isPlaying = true
        improved = nil
        let timer = Timer(timeInterval: 1 / 120, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common) // keeps going while a menu is open
        self.timer = timer
        if clock.position >= end - step * 1.5 { seek(to: beginning) } else if !isSeeking { startSound() }
    }

    func pause() {
        guard isPlaying else { return }
        isPlaying = false
        timer?.invalidate()
        timer = nil
        sound.pause()
        meters.levels = .init()
        if !isSeeking { paused() }
    }

    /// Starts the sound at the moment on screen, or goes on where it was paused.
    private func startSound() {
        hostStart = (.infinity, clock.position) // time stands still until the sound is there
        if isSoundReady { return startClock() }
        guard let info, let clip, info.soundCodec != nil else { return startClock() }
        let position = clock.position, command: EngineCommand
        if hearing == .after, let trial { command = .liveSound(of: trial.file, from: max(0, position - trial.from)) }
        else if hearing == .after { command = .liveSound(of: clip, from: position, treatment: soundSettings.needsEngine ? soundSettings.treatment : .untouched, delayMS: soundSettings.delayMS, report: soundSettings.report) }
        else { command = .liveSound(of: clip, from: position) }
        followSound()
        sound.load(command, from: position) { [weak self] hasSound in
            guard let self else { return }
            self.isSoundReady = hasSound
            if self.isPlaying && !self.isSeeking { self.startClock() }
        }
    }

    private func startClock() {
        hostStart = (CACurrentMediaTime(), clock.position)
        if isSoundReady { sound.play() }
    }

    /// Plays the other version, or the same one with its new settings, from the same moment.
    private func reloadSound() {
        isSoundReady = false
        if isPlaying && !isSeeking { startSound() }
    }
    private func followSound() { sound.follow(hearing == .after && trial == nil ? soundSettings.plan : nil) }

    private func tick() {
        guard isPlaying, !isSeeking, let info, let feed else { return }
        let position = sound.position ?? hostStart.position + max(0, CACurrentMediaTime() - hostStart.time)
        guard position.isFinite else { return }
        if isSoundReady { meters.levels = sound.levels(at: position) }
        if position >= end || feed.hasEnded { return seek(to: beginning) }
        let wanted = Int(((position - feedStart) * info.rate.value).rounded(.down))
        var newest: (CVPixelBuffer, CVPixelBuffer?)?
        while nextIndex + (newest == nil ? 0 : 1) <= wanted, let next = takeNext() {
            if newest != nil { nextIndex += 1 } // the one before came too late to be shown
            newest = next
        }
        if let newest { show(newest.0, newest.1) }
        else if Double(wanted - nextIndex) > info.rate.value { seek(to: position + 0.5) } // this Mac can't keep up, so skip ahead
    }
}
