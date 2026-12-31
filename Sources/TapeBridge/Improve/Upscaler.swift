import Foundation
import TapeBridgeKit

/// How the picture is made larger or sharper, if at all.
enum Upscaler: Hashable {
    /// Leaves the picture's size alone, or only stretches it smoothly.
    case none, plain
    case apple
    /// One of the `ModelStore`'s, by its id.
    case model(String)

    var usesAI: Bool { self != .none && self != .plain }
}

/// Everything needed to make a `PictureModel`, which can only be used from one thread and for one size.
struct ModelRecipe: Equatable {
    let upscaler: Upscaler
    let model: ModelStore.Model?
    let strength: Double
    let width: Int, height: Int, enlargement: Int

    /// Takes a few seconds for some models, so not on the main thread.
    func make() throws -> PictureModel {
        guard let model else { return try AppleModels.make(width: width, height: height) }
        return try NetworkModel(ModelStore.network(model, strength: strength), width: width, height: height, enlargement: enlargement)
    }
}
