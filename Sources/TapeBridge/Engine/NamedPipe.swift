import Foundation

/// A pipe with a name, through which the engine passes pictures and sound.
/// Opening it waits for the other side, so do that away from the main thread.
final class NamedPipe {
    enum Direction { case reading, writing }

    let path: String
    private let folder: URL
    private let lock = NSLock()
    private var isClosed = false

    init() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("tapebridge-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        path = folder.appendingPathComponent("pipe").path
        guard mkfifo(path, 0o600) == 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
    }
    deinit { close() }

    /// Nil if the pipe was closed instead of being opened from the other side.
    func open(_ direction: Direction) -> PipeEnd? {
        let descriptor = Darwin.open(path, (direction == .reading ? O_RDONLY : O_WRONLY) | O_CLOEXEC)
        guard descriptor >= 0 else { return nil }
        let end = PipeEnd(descriptor)
        return lock.withLock { isClosed } ? nil : end
    }

    /// Removes the name and lets go of anyone still waiting to open it. Ends that are already open keep working.
    func close() {
        guard lock.withLock({ () -> Bool in defer { isClosed = true }; return !isClosed }) else { return }
        // Being both a reader and a writer for a moment is what a waiting side is waiting for.
        let descriptor = Darwin.open(path, O_RDWR | O_NONBLOCK | O_CLOEXEC)
        try? FileManager.default.removeItem(at: folder)
        guard descriptor >= 0 else { return }
        DispatchQueue.global().asyncAfter(deadline: .now() + 1) { Darwin.close(descriptor) }
    }
}

/// One open end of a pipe. Reads and writes whole blocks.
final class PipeEnd {
    private let descriptor: Int32

    init(_ descriptor: Int32) {
        self.descriptor = descriptor
        _ = fcntl(descriptor, F_SETNOSIGPIPE, 1) // the engine may stop at any time, which shouldn't end the app
    }
    deinit { Darwin.close(descriptor) }

    /// How many bytes arrived: fewer than asked for only at the end.
    func read(into target: UnsafeMutableRawPointer, count: Int) -> Int {
        var done = 0
        while done < count {
            let got = Darwin.read(descriptor, target + done, count - done)
            if got > 0 { done += got } else if got == 0 || errno != EINTR { break }
        }
        return done
    }

    /// False if the other side is gone.
    func write(_ source: UnsafeRawPointer, count: Int) -> Bool {
        var done = 0
        while done < count {
            let put = Darwin.write(descriptor, source + done, count - done)
            if put > 0 { done += put } else if errno != EINTR { return false }
        }
        return true
    }
}
