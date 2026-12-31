import CoreVideo
import TapeBridgeKit

/// Shows what an AI model makes of the picture on screen, and learns how fast this Mac is at it.
/// Results arrive on the main thread; only the newest request gets one.
final class StillImprover {
    struct Result { let picture: CVPixelBuffer, secondsPerPicture: Double }

    private let queue = DispatchQueue(label: "dev.tapebridge.still", qos: .userInitiated)
    private var newest = 0
    /// Making a model takes much longer than using it.
    private var kept: (recipe: ModelRecipe, model: PictureModel)?

    func improve(_ still: CVPixelBuffer, crop: CropRect?, with recipe: ModelRecipe, finished: @escaping (Swift.Result<Result, Error>) -> Void) {
        newest += 1
        let request = newest
        queue.async { [self] in
            guard DispatchQueue.main.sync(execute: { request == newest }) else { return }
            let result = Swift.Result { try improve(still, crop, recipe) }
            DispatchQueue.main.async { if request == self.newest { finished(result) } }
        }
    }

    /// Forgets anything still being worked on.
    func cancel() { newest += 1 }
    /// Frees the memory a model takes, which can be a gigabyte.
    func rest() {
        cancel()
        queue.async { self.kept = nil }
    }

    private func improve(_ still: CVPixelBuffer, _ crop: CropRect?, _ recipe: ModelRecipe) throws -> Result {
        let picture = try crop.map { try still.cropped(to: $0) } ?? still
        // Apple's noise filter remembers earlier pictures, so it starts afresh each time.
        let isNew = kept?.recipe != recipe || recipe.upscaler == .apple
        if isNew { kept = nil; kept = (recipe, try recipe.make()) }
        guard let model = kept?.model else { throw NetworkModel.Problem.failed }
        if isNew, recipe.upscaler != .apple { _ = try model.improve(try PicturePool(width: recipe.width, height: recipe.height).take()) } // the first time is always slow
        let start = Date()
        guard let better = try model.improve(picture) else { throw NetworkModel.Problem.failed }
        return Result(picture: better, secondsPerPicture: Date().timeIntervalSince(start))
    }
}
