import CoreVideo
import VideoToolbox

/// The video models built into macOS: a noise filter that compares neighbouring pictures, then an upscaler
/// that doubles width and height. Nothing has to be downloaded.
enum AppleModels {
    /// They need Apple silicon and macOS 26.
    static var isAvailable: Bool {
        #if compiler(>=6.2) && arch(arm64)
        if #available(macOS 26, *) { return VTLowLatencySuperResolutionScalerConfiguration.isSupported && VTTemporalNoiseFilterConfiguration.isSupported }
        #endif
        return false
    }
    static let enlargement = 2

    static func accepts(width: Int, height: Int) -> Bool { width <= 1024 && height <= 576 }

    static func make(width: Int, height: Int) throws -> PictureModel {
        #if compiler(>=6.2) && arch(arm64)
        if #available(macOS 26, *) { return try AppleModel(width: width, height: height) }
        #endif
        throw AppleModelProblem.failed
    }
}

enum AppleModelProblem: LocalizedError {
    case failed
    var errorDescription: String? { "macOS couldn't improve the picture." }
}

#if compiler(>=6.2) && arch(arm64)
@available(macOS 26, *)
private final class AppleModel: PictureModel {
    private static let noiseStrength: Float = 0.3 // measured best on tape-like noise; see docs/validation.md

    private let noise = VTFrameProcessor(), scaler = VTFrameProcessor()
    private let before: Int, after: Int
    private let padded: PicturePool, noisy: PicturePool, cleaned: PicturePool, small: PicturePool, large: PicturePool, largeColour: PicturePool, finished: PicturePool
    private let converter: VTPixelTransferSession
    /// Already cleaned pictures the filter still looks back at, then the one it is on, then the ones it looks ahead to.
    private var window: [VTFrameProcessorFrame] = [], current = 0, count = 0

    init(width: Int, height: Int) throws {
        // The upscaler only takes multiples of 16, and trimmed pictures rarely are.
        let fullWidth = (width + 15) & ~15, fullHeight = (height + 15) & ~15
        let compressed = kCVPixelFormatType_Lossless_420YpCbCr8BiPlanarVideoRange, plain = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        guard let noiseSetup = VTTemporalNoiseFilterConfiguration(frameWidth: fullWidth, frameHeight: fullHeight, sourcePixelFormat: compressed) else { throw AppleModelProblem.failed }
        let scalerSetup = VTLowLatencySuperResolutionScalerConfiguration(frameWidth: fullWidth, frameHeight: fullHeight, scaleFactor: 2)
        before = noiseSetup.previousFrameCount ?? 0
        after = noiseSetup.nextFrameCount ?? 0
        padded = try PicturePool(width: fullWidth, height: fullHeight)
        noisy = try PicturePool(width: fullWidth, height: fullHeight, format: compressed, attributes: noiseSetup.sourcePixelBufferAttributes)
        cleaned = try PicturePool(width: fullWidth, height: fullHeight, format: compressed, attributes: noiseSetup.destinationPixelBufferAttributes)
        small = try PicturePool(width: fullWidth, height: fullHeight, format: plain, attributes: scalerSetup.sourcePixelBufferAttributes)
        large = try PicturePool(width: fullWidth * 2, height: fullHeight * 2, format: plain, attributes: scalerSetup.destinationPixelBufferAttributes)
        largeColour = try PicturePool(width: fullWidth * 2, height: fullHeight * 2)
        finished = try PicturePool(width: width * 2, height: height * 2)
        var session: VTPixelTransferSession?
        VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &session)
        guard let session else { throw AppleModelProblem.failed }
        converter = session
        try noise.startSession(configuration: noiseSetup)
        try scaler.startSession(configuration: scalerSetup)
    }
    deinit {
        noise.endSession()
        scaler.endSession()
    }

    func add(_ picture: CVPixelBuffer) throws -> CVPixelBuffer? {
        let whole = try padded.take()
        whole.copyTopLeft(of: picture)
        let ready = try convert(whole, into: noisy)
        guard let frame = VTFrameProcessorFrame(buffer: ready, presentationTimeStamp: CMTime(value: CMTimeValue(count), timescale: 60)) else { throw AppleModelProblem.failed }
        count += 1
        window.append(frame)
        return window.count - 1 - current >= after ? try next() : nil
    }

    /// Cleans the next waiting picture, with fewer to look ahead to near the end.
    func next() throws -> CVPixelBuffer? {
        guard current < window.count else { return nil }
        let frame = window[current]
        let following = Array(window.dropFirst(current + 1).prefix(after)), previous = Array(window[max(0, current - before)..<current].reversed())
        guard let output = VTFrameProcessorFrame(buffer: try cleaned.take(), presentationTimeStamp: frame.presentationTimeStamp),
              let job = VTTemporalNoiseFilterParameters(sourceFrame: frame, nextFrames: following, previousFrames: previous, destinationFrame: output,
                                                        filterStrength: Self.noiseStrength, hasDiscontinuity: previous.isEmpty) else { throw AppleModelProblem.failed }
        try Self.run(job, on: noise)
        current += 1
        if current > before { window.removeFirst(); current -= 1 }
        return try enlarge(output)
    }

    private func enlarge(_ frame: VTFrameProcessorFrame) throws -> CVPixelBuffer {
        guard let input = VTFrameProcessorFrame(buffer: try convert(frame.buffer, into: small), presentationTimeStamp: frame.presentationTimeStamp),
              let output = VTFrameProcessorFrame(buffer: try large.take(), presentationTimeStamp: frame.presentationTimeStamp) else { throw AppleModelProblem.failed }
        try Self.run(VTLowLatencySuperResolutionScalerParameters(sourceFrame: input, destinationFrame: output), on: scaler)
        let result = try finished.take()
        result.copyTopLeft(of: try convert(output.buffer, into: largeColour)) // leaves the padding behind
        return result
    }

    /// Swift only offers a version that doesn't wait, but the caller has a thread of its own for this.
    private static func run(_ job: any VTFrameProcessorParameters, on processor: VTFrameProcessor) throws {
        let done = DispatchSemaphore(value: 0)
        var problem: Error?
        processor.process(parameters: job) { _, error in
            problem = error
            done.signal()
        }
        done.wait()
        if let problem { throw problem }
    }

    private func convert(_ picture: CVPixelBuffer, into pool: PicturePool) throws -> CVPixelBuffer {
        let result = try pool.take()
        // Any one definition of colour works, as long as the way back uses the same.
        for buffer in [picture, result] { CVBufferSetAttachment(buffer, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2, .shouldPropagate) }
        guard VTPixelTransferSessionTransferImage(converter, from: picture, to: result) == noErr else { throw AppleModelProblem.failed }
        return result
    }
}

private extension CVPixelBuffer {
    /// Copies the top left of a four-byte picture. If this one is larger, the last column and row are repeated.
    func copyTopLeft(of source: CVPixelBuffer) {
        let have = source.size, need = size
        source.withBytes(readOnly: true) { from, fromRow in
            withBytes(readOnly: false) { to, toRow in
                for y in 0..<need.height {
                    let line = from + min(y, have.height - 1) * fromRow, new = to + y * toRow
                    memcpy(new, line, min(have.width, need.width) * 4)
                    for x in stride(from: have.width, to: need.width, by: 1) { memcpy(new + x * 4, line + (have.width - 1) * 4, 4) }
                }
            }
        }
    }
}
#endif
