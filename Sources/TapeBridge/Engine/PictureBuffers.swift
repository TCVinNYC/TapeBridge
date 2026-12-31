import CoreGraphics
import CoreVideo
import Foundation
import TapeBridgeKit

enum PictureError: Error { case outOfMemory }

/// Hands out pictures of one size, and reuses their memory. Four bytes a pixel, blue first, unless told otherwise.
final class PicturePool {
    let width: Int, height: Int
    private let pool: CVPixelBufferPool

    init(width: Int, height: Int, format: OSType = kCVPixelFormatType_32BGRA, attributes: [String: Any]? = nil) throws {
        self.width = width
        self.height = height
        var all = attributes ?? [:], pool: CVPixelBufferPool?
        all[kCVPixelBufferWidthKey as String] = width
        all[kCVPixelBufferHeightKey as String] = height
        all[kCVPixelBufferPixelFormatTypeKey as String] = format
        all[kCVPixelBufferIOSurfacePropertiesKey as String] = [String: Any]()
        all[kCVPixelBufferMetalCompatibilityKey as String] = true
        CVPixelBufferPoolCreate(nil, nil, all as CFDictionary, &pool)
        guard let pool else { throw PictureError.outOfMemory }
        self.pool = pool
    }

    func take() throws -> CVPixelBuffer {
        var picture: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &picture)
        guard let picture else { throw PictureError.outOfMemory }
        return picture
    }
}

/// Reads and writes pictures as the engine passes them: rows of four-byte pixels with nothing in between.
final class PictureStream {
    private let end: PipeEnd
    private var scratch = Data()

    init(_ end: PipeEnd) { self.end = end }

    /// False at the end.
    func read(into picture: CVPixelBuffer) -> Bool {
        let row = CVPixelBufferGetWidth(picture) * 4, height = CVPixelBufferGetHeight(picture)
        if scratch.count != row * height { scratch = Data(count: row * height) }
        return scratch.withUnsafeMutableBytes { bytes in
            guard end.read(into: bytes.baseAddress!, count: row * height) == row * height else { return false }
            picture.copyRows(from: UnsafeRawBufferPointer(bytes))
            return true
        }
    }

    /// False if nobody is listening any more.
    func write(_ picture: CVPixelBuffer) -> Bool {
        scratch = picture.tightBytes(reusing: scratch)
        return scratch.withUnsafeBytes { end.write($0.baseAddress!, count: $0.count) }
    }
}

extension CVPixelBuffer {
    var size: (width: Int, height: Int) { (CVPixelBufferGetWidth(self), CVPixelBufferGetHeight(self)) }

    func withBytes<Result>(readOnly: Bool, _ work: (_ start: UnsafeMutableRawPointer, _ row: Int) throws -> Result) rethrows -> Result {
        let flags: CVPixelBufferLockFlags = readOnly ? .readOnly : []
        CVPixelBufferLockBaseAddress(self, flags)
        defer { CVPixelBufferUnlockBaseAddress(self, flags) }
        return try work(CVPixelBufferGetBaseAddress(self)!, CVPixelBufferGetBytesPerRow(self))
    }

    /// Fills this four-byte picture from rows with nothing in between.
    func copyRows(from bytes: UnsafeRawBufferPointer) {
        let tight = size.width * 4
        withBytes(readOnly: false) { start, row in for y in 0..<size.height { memcpy(start + y * row, bytes.baseAddress! + y * tight, tight) } }
    }

    func tightBytes(reusing old: Data = Data()) -> Data {
        let tight = size.width * 4
        var data = old.count == tight * size.height ? old : Data(count: tight * size.height)
        data.withUnsafeMutableBytes { target in
            withBytes(readOnly: true) { start, row in for y in 0..<size.height { memcpy(target.baseAddress! + y * tight, start + y * row, tight) } }
        }
        return data
    }

    /// For measuring edges and colours.
    var frame: PictureFrame? { PictureFrame(bgra: tightBytes(), width: size.width, height: size.height) }

    /// A copy of one part.
    func cropped(to area: CropRect) throws -> CVPixelBuffer {
        let part = try PicturePool(width: area.width, height: area.height).take()
        withBytes(readOnly: true) { from, fromRow in
            part.withBytes(readOnly: false) { to, toRow in
                for y in 0..<area.height { memcpy(to + y * toRow, from + (area.y + y) * fromRow + area.x * 4, area.width * 4) }
            }
        }
        return part
    }

    /// A small copy, for a list or a timeline.
    func thumbnail(height: Int) -> CGImage? {
        let width = height * size.width / max(1, size.height)
        guard let colours = CGColorSpace(name: CGColorSpace.sRGB), let provider = CGDataProvider(data: tightBytes() as CFData),
              let image = CGImage(width: size.width, height: size.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size.width * 4, space: colours,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue).union(.byteOrder32Little), provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: colours, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }
}
