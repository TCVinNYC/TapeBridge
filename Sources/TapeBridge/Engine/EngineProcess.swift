import Foundation
import TapeBridgeKit

/// One run of the capture engine. Create it, start it, and it reports back until `exited`,
/// which is always called exactly once and last. Every callback arrives on the main thread.
final class EngineProcess {
    struct Callbacks {
        var event: (EngineEvent) -> Void
        var log: (String) -> Void
        var picture: (LivePicture) -> Void = { _ in }
        var exited: (_ succeeded: Bool) -> Void
    }

    private static let helpers: URL = {
        #if DEBUG // tests run outside the app
        if let engine = ProcessInfo.processInfo.environment["TAPEBRIDGE_ENGINE"] { return URL(fileURLWithPath: engine).deletingLastPathComponent() }
        #endif
        return Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers", isDirectory: true)
    }()
    private static let program = helpers.appendingPathComponent("usbtv-capture")
    /// False if someone has moved pieces out of the app.
    static var isInstalled: Bool {
        ["usbtv-capture", "ffmpeg", "ffprobe"].allSatisfy { FileManager.default.isExecutableFile(atPath: helpers.appendingPathComponent($0).path) }
    }

    private let process = Process(), control = Pipe()
    private let callbacks: Callbacks
    private let folder: URL
    private let liveSound: LiveSoundReader?
    private var pictures: PictureWatcher?

    /// `liveSound` plays the tape while this runs. Leave it out, with `frameHeight`, for jobs that only convert a file.
    init(_ command: EngineCommand, frameHeight: Int? = nil, liveSound: LiveSoundReader? = nil,
         priority: QualityOfService = .userInitiated, callbacks: Callbacks) throws {
        self.callbacks = callbacks
        self.liveSound = liveSound
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("tapebridge-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        var command = command
        if let frameHeight {
            let file = folder.appendingPathComponent("picture.yuyv")
            command = command.adding("--preview", file.path)
            pictures = PictureWatcher(file: file, height: frameHeight, found: callbacks.picture)
        }
        if let liveSound {
            let pipe = folder.appendingPathComponent("sound.pipe").path
            liveSound.listen(at: pipe)
            command = command.adding("--live-sound", pipe)
        }
        if let look = command.colours {
            let file = folder.appendingPathComponent("look.cube")
            try look.cubeFile().write(to: file)
            command = command.adding("--look", file.path)
        }
        process.executableURL = Self.program
        process.arguments = command.arguments
        process.standardInput = control
        // Speaking to an engine that has just ended is harmless; without this it would end the app.
        _ = fcntl(control.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        process.qualityOfService = priority
    }

    func start() {
        // Finished means the process has ended and everything it said has been delivered.
        let finished = DispatchGroup()
        process.standardOutput = lines(finished) { [callbacks] in if let event = EngineEvent(line: $0) { callbacks.event(event) } }
        process.standardError = lines(finished, deliver: callbacks.log)
        finished.enter()
        process.terminationHandler = { _ in finished.leave() }
        var started = true
        do { try process.run() } catch {
            started = false
            callbacks.log(error.localizedDescription)
            [process.standardOutput, process.standardError].forEach { try? ($0 as? Pipe)?.fileHandleForWriting.close() }
            finished.leave()
        }
        pictures?.start()
        finished.notify(queue: .main) { [self] in
            pictures?.stop()
            liveSound?.stopListening()
            try? FileManager.default.removeItem(at: folder)
            callbacks.exited(started && process.terminationStatus == 0)
        }
    }

    /// Asks the engine to finish. A recording is completed and saved first; `exited` follows.
    func stop() { if process.isRunning { process.interrupt() } }
    /// The same for a recording, but leaves out everything after the first `seconds`.
    func stop(keeping seconds: Double) { say(EngineCommand.stop(keeping: seconds)) }
    /// Whether the pictures come with a version that shows what noise reduction does. This never changes a recording.
    func previewNoise(_ on: Bool) { say(EngineCommand.previewNoise(on)) }
    private func say(_ words: Data) { try? control.fileHandleForWriting.write(contentsOf: words) }

    private func lines(_ finished: DispatchGroup, deliver: @escaping (String) -> Void) -> Pipe {
        let pipe = Pipe()
        var partial = Data()
        finished.enter()
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            partial.append(data)
            var complete: [String] = []
            while let end = partial.firstIndex(of: UInt8(ascii: "\n")) {
                complete.append(String(decoding: partial[partial.startIndex..<end], as: UTF8.self))
                partial = Data(partial[(end + 1)...])
            }
            if !complete.isEmpty { DispatchQueue.main.async { complete.forEach(deliver) } }
            if data.isEmpty {
                handle.readabilityHandler = nil
                DispatchQueue.main.async { finished.leave() }
            }
        }
        return pipe
    }
}

/// Reads the tape's sound from a named pipe while an engine runs.
protocol LiveSoundReader: AnyObject {
    /// Creates the pipe. The engine is told to write to it.
    func listen(at path: String)
    func stopListening()
}
