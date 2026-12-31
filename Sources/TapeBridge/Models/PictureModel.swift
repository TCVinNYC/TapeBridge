import CoreVideo

/// Improves pictures one after another. Some models look at neighbouring pictures, so a result can come later
/// than its original, but always in the same order and exactly one for each.
/// Each call takes a while; use one thread at a time, and not the main one.
protocol PictureModel: AnyObject {
    /// Takes the next picture (four bytes a pixel, blue first) and returns the oldest one that is finished, if any.
    func add(_ picture: CVPixelBuffer) throws -> CVPixelBuffer?
    /// After the last picture: returns those still held back, one by one, then nil.
    func next() throws -> CVPixelBuffer?
}

extension PictureModel {
    func next() throws -> CVPixelBuffer? { nil }

    /// Improves a single picture on its own.
    func improve(_ picture: CVPixelBuffer) throws -> CVPixelBuffer? { try add(picture) ?? next() }
}
