import CoreVideo
import TapeBridgeKit

/// Makes a new movie from a clip. With an AI model, every picture passes through it on the way.
/// Use it from the main thread.
final class ClipRender {
    enum Problem: LocalizedError {
        case notSaved
        var errorDescription: String? { "The movie couldn't be saved. Check that there is enough room on the disk." }
    }

    private let input: NamedPipe?, output: NamedPipe?
    private var engine: EngineProcess?
    private let state = NSLock()
    private var isCancelled = false, modelProblem: Error?

    /// `progress` gets the seconds of the new movie that are finished. `finished` is called once, unless this is cancelled.
    init(_ clip: URL, info: ClipInfo, edit: ClipEdit, report: SoundReport?, to file: URL, priority: QualityOfService,
         model: (() throws -> PictureModel)? = nil, progress: @escaping (Double) -> Void, finished: @escaping (Error?) -> Void) throws {
        var command: EngineCommand
        if let report, model == nil, edit.canKeepPicture(of: info, fileExtension: clip.pathExtension) {
            command = .fixSound(of: clip, to: file, treatment: edit.sound, delayMS: edit.delayMS, report: report)
        } else { command = .render(clip, info: info, to: file, edit: edit, report: report) }
        input = model == nil ? nil : try NamedPipe()
        output = model == nil ? nil : try NamedPipe()
        if let input, let output { command = command.adding("--detour", "\(input.path):\(output.path)") }

        engine = try EngineProcess(command, priority: priority, callbacks: .init(
            event: { if case .progress(let seconds) = $0 { progress(seconds) } },
            log: { _ in },
            exited: { [self] succeeded in // keeps this alive until the engine is done
                engine = nil
                closePipes()
                let (isCancelled, problem) = state.withLock { (self.isCancelled, modelProblem) }
                if !isCancelled { finished(problem ?? (succeeded ? nil : Problem.notSaved)) }
            }))
        if let input, let output, let model {
            let crop = edit.crop(of: info), size = (width: crop?.width ?? info.width, height: crop?.height ?? info.height)
            let thread = Thread { [weak self] in
                do { try Self.pass(size, from: input, through: model, to: output) } catch { self?.fail(error) }
            }
            thread.qualityOfService = priority
            thread.stackSize = 8 << 20 // Metal needs a deep stack to prepare a large network
            thread.start()
        }
        engine?.start()
    }

    /// Stops, and leaves no unfinished file behind.
    func cancel() {
        state.withLock { isCancelled = true }
        engine?.stop()
        closePipes()
    }

    private func closePipes() { [input, output].forEach { $0?.close() } }

    private func fail(_ error: Error) {
        state.withLock { modelProblem = error }
        DispatchQueue.main.async {
            self.engine?.stop()
            self.closePipes()
        }
    }

    private static func pass(_ size: (width: Int, height: Int), from input: NamedPipe, through makeModel: () throws -> PictureModel, to output: NamedPipe) throws {
        let model = try makeModel(), pool = try PicturePool(width: size.width, height: size.height)
        guard let source = input.open(.reading).map(PictureStream.init), let target = output.open(.writing).map(PictureStream.init) else { return }
        while true {
            let picture = try pool.take()
            guard source.read(into: picture) else { break }
            if let better = try model.add(picture), !target.write(better) { return }
        }
        while let better = try model.next() { if !target.write(better) { return } }
    }
}
