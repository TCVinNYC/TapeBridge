import AVFoundation
import TapeBridgeKit

/// Plays the tape's sound through the Mac while it is being captured, so people can hear for
/// themselves that it's fine. Off until asked for.
final class LiveSound: LiveSoundReader {
    private enum Frames {
        static let headStart = 9_600 // 0.2 s: adapters deliver sound in 0.1 s bursts
        static let tooLate = 28_800  // 0.6 s behind: skip ahead rather than drift out of step with the picture
    }
    private let queue = DispatchQueue(label: "dev.tapebridge.live-sound", qos: .userInteractive)
    private let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var reader: DispatchSourceRead?
    private var held = Data()
    private var queuedFrames = 0
    private var restartObserver: NSObjectProtocol?
    private var volume = LiveVolume()

    deinit { if let restartObserver { NotificationCenter.default.removeObserver(restartObserver) } }

    func setPlaying(_ playing: Bool) {
        queue.async { playing ? self.startPlayer() : self.stopPlayer() }
    }

    /// Matches what will be saved. Nil means the sound is saved untouched.
    func follow(_ plan: SoundPlan?) { queue.async { self.volume.follow(plan) } }

    /// Creates a named pipe at `path` and plays whatever the engine writes to it.
    func listen(at path: String) {
        guard mkfifo(path, 0o600) == 0 else { return }
        // Opened for writing too, so the pipe never reports its end while the engine is still starting.
        let descriptor = Darwin.open(path, O_RDWR | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: queue)
        source.setEventHandler { [weak self] in
            var bytes = [UInt8](repeating: 0, count: 16_384)
            let count = Darwin.read(descriptor, &bytes, bytes.count)
            if count > 0 { self?.receive(Data(bytes[0..<count])) }
        }
        source.setCancelHandler { Darwin.close(descriptor) }
        source.resume()
        queue.async {
            self.reader?.cancel()
            self.reader = source
            self.held = Data()
        }
    }

    func stopListening() {
        queue.async {
            self.reader?.cancel()
            self.reader = nil
            self.held = Data()
        }
    }

    private func startPlayer() {
        guard engine == nil else { return }
        let engine = AVAudioEngine(), player = AVAudioPlayerNode()
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        guard (try? engine.start()) != nil else { return }
        player.play()
        self.engine = engine
        self.player = player
        queuedFrames = 0
        // Plugging in headphones stops the engine; start again on the new output.
        restartObserver = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
            self?.queue.async {
                self?.stopPlayer()
                self?.startPlayer()
            }
        }
    }

    private func stopPlayer() {
        if let restartObserver { NotificationCenter.default.removeObserver(restartObserver) }
        restartObserver = nil
        player?.stop()
        engine?.stop()
        player = nil
        engine = nil
        held = Data()
    }

    private func receive(_ sound: Data) {
        guard player != nil, queuedFrames < Frames.tooLate else { return }
        held.append(sound)
        let frames = held.count / 4
        guard frames > 0, queuedFrames > 0 || frames >= Frames.headStart else { return }
        schedule(held.prefix(frames * 4), frames: frames)
        held = Data(held.dropFirst(frames * 4))
    }

    private func schedule(_ sound: Data, frames: Int) {
        guard let player, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)), let channels = buffer.floatChannelData else { return }
        buffer.frameLength = AVAudioFrameCount(frames)
        sound.withUnsafeBytes { raw in
            func sample(_ i: Int) -> Float { Float(raw.loadUnaligned(fromByteOffset: i * 2, as: Int16.self)) / 32_768 }
            for i in 0..<frames { (channels[0][i], channels[1][i]) = volume.apply(sample(i * 2), sample(i * 2 + 1)) }
        }
        queuedFrames += frames
        player.scheduleBuffer(buffer) { [weak self, weak player] in
            self?.queue.async { if let self, self.player === player { self.queuedFrames -= frames } }
        }
    }
}
