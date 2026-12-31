import Foundation

/// Notices each new picture the engine writes. It works off the main thread, so an open menu
/// can't freeze the preview.
final class PictureWatcher {
    private let file: URL, height: Int
    private let found: (LivePicture) -> Void
    private let queue = DispatchQueue(label: "dev.tapebridge.preview", qos: .userInteractive)
    private var timer: DispatchSourceTimer?
    private var lastChange: Date?
    private var delivering = false

    init(file: URL, height: Int, found: @escaping (LivePicture) -> Void) {
        self.file = file
        self.height = height
        self.found = found
    }

    func start() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: 1 / 30, leeway: .milliseconds(5))
        timer.setEventHandler { [weak self] in self?.look() }
        timer.resume()
        self.timer = timer
    }

    func stop() { timer?.cancel() }

    private func look() {
        guard !delivering,
              let changed = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date, changed != lastChange,
              let data = try? Data(contentsOf: file), let picture = LivePicture(data, height: height) else { return }
        lastChange = changed
        delivering = true // a busy screen skips pictures instead of queueing them
        DispatchQueue.main.async {
            self.found(picture)
            self.queue.async { self.delivering = false }
        }
    }
}
