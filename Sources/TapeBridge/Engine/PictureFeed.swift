import CoreVideo
import TapeBridgeKit

/// A clip's pictures from one moment on, read a little ahead by a thread of its own.
/// Use it from the main thread.
final class PictureFeed {
    private static let ahead = 8

    /// Called once, when the first picture is there or it's clear that there won't be one.
    var ready: () -> Void = {}

    private let pipe: NamedPipe
    private var engine: EngineProcess?
    private let condition = NSCondition() // guards everything below
    private var waiting: [CVPixelBuffer] = []
    private var isStopped = false, isAtEnd = false

    init(_ command: EngineCommand) throws {
        pipe = try NamedPipe()
        engine = try EngineProcess(command.adding("--pictures", pipe.path), callbacks: .init(
            event: { [weak self] in if case .pictures(let width, let height, _) = $0 { self?.startReading(width, height) } },
            log: { _ in },
            exited: { [weak self] _ in self?.engineExited() }))
        engine?.start()
    }
    deinit { stop() }

    /// The next picture in order, if it has arrived.
    func take() -> CVPixelBuffer? {
        condition.withLock {
            guard !waiting.isEmpty else { return nil }
            condition.signal()
            return waiting.removeFirst()
        }
    }

    var hasPicture: Bool { condition.withLock { !waiting.isEmpty } }
    var hasEnded: Bool { condition.withLock { isAtEnd && waiting.isEmpty } }

    func stop() {
        condition.withLock {
            isStopped = true
            waiting = []
            condition.broadcast()
        }
        ready = {}
        engine?.stop()
        pipe.close()
    }

    private func engineExited() {
        engine = nil
        pipe.close()
    }

    private func startReading(_ width: Int, _ height: Int) {
        let thread = Thread { [pipe, weak self] in
            var isFirst = true
            func announce() {
                guard isFirst else { return }
                isFirst = false
                DispatchQueue.main.async { self?.ready() }
            }
            if let end = pipe.open(.reading), let pool = try? PicturePool(width: width, height: height) {
                let stream = PictureStream(end)
                while let picture = try? pool.take(), stream.read(into: picture), self?.add(picture) == true { announce() }
            }
            self?.finishReading()
            announce()
        }
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    /// Waits while enough is ready. False once stopped.
    private func add(_ picture: CVPixelBuffer) -> Bool {
        condition.withLock {
            while waiting.count >= Self.ahead && !isStopped { condition.wait() }
            guard !isStopped else { return false }
            waiting.append(picture)
            return true
        }
    }
    private func finishReading() { condition.withLock { isAtEnd = true } }
}
