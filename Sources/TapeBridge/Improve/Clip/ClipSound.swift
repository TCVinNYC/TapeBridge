import AVFoundation
import QuartzCore
import TapeBridgeKit

/// Plays a clip's sound from one moment on, and tells the time that its pictures follow.
/// Use it from the main thread.
final class ClipSound {
    private enum Frames {
        static let rate = 48_000.0
        static let chunk = 4_800  // 0.1 s
        static let ahead = 14_400 // enough to never run dry, and short enough that a slider is heard at once
    }

    /// Called when the sound output changed, for example to headphones, and playing has to start again.
    var needsRestart: () -> Void = {}
    private let engine = AVAudioEngine(), node = AVAudioPlayerNode()
    private var isConnected = false
    private var feed: Feed?
    private var start = 0.0
    private var plan: SoundPlan?
    private var observer: NSObjectProtocol?

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        feed?.stop()
    }

    /// Only what comes out of the speakers. Nothing here is ever saved.
    var volume: Float = 1 { didSet { if isConnected { engine.mainMixerNode.outputVolume = volume } } }

    /// Gets ready to play what `command` sends, which begins at `start` seconds. `ready` is called with false if there is nothing to play.
    func load(_ command: EngineCommand, from start: Double, ready: @escaping (Bool) -> Void) {
        stop()
        guard connect() else { return ready(false) }
        self.start = start
        feed = try? Feed(command, node: node, plan: plan, ready: ready)
        if feed == nil { ready(false) }
    }

    /// Changes volume and channels while playing. Nil leaves the sound as it is.
    func follow(_ plan: SoundPlan?) {
        self.plan = plan
        feed?.follow(plan)
    }

    func play() { if engine.isRunning { node.play() } }
    func pause() { node.pause() }
    func stop() {
        feed?.stop()
        feed = nil
        if isConnected { node.stop() }
    }

    /// The moment being heard right now, in seconds. Nil if nothing is playing.
    var position: Double? {
        guard feed != nil, node.isPlaying, let now = node.lastRenderTime, now.isSampleTimeValid, let time = node.playerTime(forNodeTime: now) else { return nil }
        // macOS only tells when the latest block of sound plays, usually a moment from now. Some outputs use blocks as long as three
        // pictures, so without counting from there the picture would move in jumps.
        let sinceBlock = now.isHostTimeValid ? CACurrentMediaTime() - AVAudioTime.seconds(forHostTime: now.hostTime) : 0
        // Wireless headphones can be a fifth of a second behind.
        return start + max(0, Double(time.sampleTime) / time.sampleRate + sinceBlock - engine.outputNode.presentationLatency)
    }

    func levels(at position: Double) -> SoundLevels { feed?.levels(at: position - start) ?? .init() }

    private func connect() -> Bool {
        if !isConnected {
            guard engine.outputNode.outputFormat(forBus: 0).sampleRate > 0 else { return false } // no sound output at all
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: Feed.format)
            engine.mainMixerNode.outputVolume = volume
            isConnected = true
            observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in self?.needsRestart() }
        }
        return engine.isRunning || (try? engine.start()) != nil
    }

    /// Moves sound from one engine process to the player, on a thread of its own.
    private final class Feed {
        static let format = AVAudioFormat(standardFormatWithSampleRate: Frames.rate, channels: 2)!

        private let pipe: NamedPipe, node: AVAudioPlayerNode
        private var process: EngineProcess?
        private let condition = NSCondition() // guards everything below
        private var queuedFrames = 0, isStopped = false
        private var volume = LiveVolume()
        private var peaks: [SoundLevels] = []

        init(_ command: EngineCommand, node: AVAudioPlayerNode, plan: SoundPlan?, ready: @escaping (Bool) -> Void) throws {
            self.node = node
            pipe = try NamedPipe()
            volume.follow(plan)
            process = try EngineProcess(command.adding("--live-sound", pipe.path), callbacks: .init(event: { _ in }, log: { _ in }, exited: { [weak self] _ in
                self?.process = nil
                self?.pipe.close()
            }))
            let thread = Thread { [weak self, pipe] in
                var isWaiting = true
                func announce(_ hasSound: Bool) {
                    guard isWaiting else { return }
                    isWaiting = false
                    DispatchQueue.main.async { if self?.condition.withLock({ self?.isStopped }) == false { ready(hasSound) } }
                }
                if let end = pipe.open(.reading) {
                    var bytes = [Int16](repeating: 0, count: Frames.chunk * 2), position = 0
                    while true {
                        let frames = bytes.withUnsafeMutableBytes { end.read(into: $0.baseAddress!, count: $0.count) } / 4
                        guard frames > 0, let self, self.schedule(bytes, frames: frames, at: position) else { break }
                        position += frames
                        announce(true)
                    }
                }
                announce(false)
            }
            thread.qualityOfService = .userInteractive
            thread.start()
            process?.start()
        }

        func follow(_ plan: SoundPlan?) { condition.withLock { volume.follow(plan) } }

        func stop() {
            condition.withLock {
                isStopped = true
                condition.broadcast()
            }
            process?.stop()
            pipe.close()
        }

        func levels(at seconds: Double) -> SoundLevels? {
            condition.withLock {
                let index = Int(seconds * Frames.rate) / Frames.chunk
                return peaks.indices.contains(index) ? peaks[index] : nil
            }
        }

        /// False once stopped.
        private func schedule(_ sound: [Int16], frames: Int, at position: Int) -> Bool {
            guard let buffer = AVAudioPCMBuffer(pcmFormat: Self.format, frameCapacity: AVAudioFrameCount(frames)), let channels = buffer.floatChannelData else { return false }
            buffer.frameLength = AVAudioFrameCount(frames)
            condition.lock()
            while queuedFrames >= Frames.ahead && !isStopped { condition.wait() }
            guard !isStopped else {
                condition.unlock()
                return false
            }
            var loudest = SIMD2<Float>(0, 0)
            for i in 0..<frames {
                let (left, right) = volume.apply(Float(sound[i * 2]) / 32_768, Float(sound[i * 2 + 1]) / 32_768)
                (channels[0][i], channels[1][i]) = (left, right)
                loudest = SIMD2(max(loudest.x, abs(left)), max(loudest.y, abs(right)))
            }
            peaks.append(.init(peakLeft: Double(loudest.x), peakRight: Double(loudest.y)))
            queuedFrames += frames
            defer { condition.unlock() } // only now, so nothing is added to the player after stopping
            // Placed at an exact moment, so sound that arrives late is skipped instead of drifting behind the picture.
            node.scheduleBuffer(buffer, at: AVAudioTime(sampleTime: AVAudioFramePosition(position), atRate: Frames.rate)) { [weak self] in
                guard let self else { return }
                self.condition.withLock {
                    self.queuedFrames -= frames
                    self.condition.signal()
                }
            }
            return true
        }
    }
}
