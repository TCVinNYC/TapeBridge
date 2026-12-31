import Foundation
import TapeBridgeKit

/// Works on finished movies one at a time and in the background, so the next tape can already be recording.
final class JobQueue {
    struct Job {
        let command: EngineCommand
        let finished: (_ succeeded: Bool) -> Void
    }

    private var waiting: [Job] = []
    private var running: EngineProcess?
    private let log: (String) -> Void
    /// Called each time the last job is done.
    var becameIdle: () -> Void = {}
    var isIdle: Bool { running == nil && waiting.isEmpty }

    init(log: @escaping (String) -> Void) { self.log = log }

    func add(_ job: Job) {
        waiting.append(job)
        startNext()
    }

    private func startNext() {
        guard running == nil, !waiting.isEmpty else { return }
        let job = waiting.removeFirst()
        let callbacks = EngineProcess.Callbacks(event: { _ in }, log: log, exited: { [weak self] in self?.finish(job, succeeded: $0) })
        guard let engine = try? EngineProcess(job.command, priority: .utility, callbacks: callbacks) else { return finish(job, succeeded: false) }
        running = engine
        engine.start()
    }

    private func finish(_ job: Job, succeeded: Bool) {
        running = nil
        job.finished(succeeded)
        startNext()
        if isIdle { becameIdle() }
    }
}
