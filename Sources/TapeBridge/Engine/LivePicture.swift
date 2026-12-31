import CoreGraphics
import Foundation
import TapeBridgeKit

/// The newest picture from the tape.
struct LivePicture {
    let frame: PictureFrame, image: CGImage
    /// The same moment with its noise reduced, while that is being previewed.
    let cleaned: CGImage?

    /// Reads what the engine keeps in its preview file: one picture, or two of the same size, one above the other.
    init?(_ data: Data, height: Int) {
        let size = PictureFrame.tapeWidth * height * 2, hasBoth = data.count == size * 2
        guard let frame = PictureFrame(bytes: hasBoth ? data.prefix(size) : data, height: height), let image = PreviewImage.make(from: frame, isWhole: hasBoth) else { return nil }
        self.frame = frame
        self.image = image
        cleaned = hasBoth ? PictureFrame(bytes: data.suffix(size), height: height).flatMap { PreviewImage.make(from: $0, isWhole: true) } : nil
    }
}

enum PreviewImage {
    /// Converts one raw picture for the screen. Unless it `isWhole`, it is two moments line by line, and only one of them
    /// is shown, with its lines doubled, so movement doesn't look torn the way raw interlaced video does.
    static func make(from frame: PictureFrame, isWhole: Bool) -> CGImage? {
        let width = frame.width, height = frame.height
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        frame.bytes.withUnsafeBytes { source in
            pixels.withUnsafeMutableBufferPointer { target in
                for y in stride(from: 0, to: height, by: isWhole ? 1 : 2) {
                    let line = y * width * 4
                    convertLine(source, at: y * width * 2, to: target, at: line, width: width)
                    guard !isWhole else { continue }
                    let copy = target.baseAddress! + line
                    (copy + width * 4).update(from: copy, count: width * 4)
                }
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData), let colours = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: colours,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider,
                       decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// Standard-definition (BT.601) YUYV to RGB, two pixels at a time.
    private static func convertLine(_ source: UnsafeRawBufferPointer, at start: Int, to target: UnsafeMutableBufferPointer<UInt8>, at output: Int, width: Int) {
        func clamp(_ value: Int) -> UInt8 { UInt8(max(0, min(255, value))) }
        for pair in 0..<width / 2 {
            let i = start + pair * 4
            let u = Int(source[i + 1]) - 128, v = Int(source[i + 3]) - 128
            for side in 0...1 {
                let luma = max(0, Int(source[i + side * 2]) - 16) * 298 + 128
                let o = output + (pair * 2 + side) * 4
                target[o] = clamp((luma + 409 * v) >> 8)
                target[o + 1] = clamp((luma - 100 * u - 208 * v) >> 8)
                target[o + 2] = clamp((luma + 516 * u) >> 8)
            }
        }
    }
}
