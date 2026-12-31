import CoreImage
import MetalKit
import TapeBridgeKit

/// What a `ComparisonView` shows: a picture as it is, and optionally how it will be.
final class ComparisonPicture: ObservableObject {
    struct Version {
        var image: CIImage
        /// The part to show, in the image's own pixels.
        var crop: CropRect?
        var look = Look()

        init(_ image: CIImage, crop: CropRect? = nil, look: Look = Look()) {
            self.image = image
            self.crop = crop
            self.look = look
        }
        init(_ picture: CVPixelBuffer, crop: CropRect? = nil, look: Look = Look()) {
            self.init(CIImage(cvPixelBuffer: picture, options: [.colorSpace: NSNull()]), crop: crop, look: look)
        }
        init(_ picture: CGImage, crop: CropRect? = nil, look: Look = Look()) {
            self.init(CIImage(cgImage: picture, options: [.colorSpace: NSNull()]), crop: crop, look: look)
        }
    }

    @Published private(set) var isEmpty = true
    private(set) var before: Version?, after: Version?
    fileprivate weak var screen: ScreenView?

    /// Without `after`, only the one picture is shown.
    func show(_ before: Version?, after: Version? = nil) {
        self.before = before
        self.after = after
        if isEmpty != (before == nil) { isEmpty = before == nil }
        screen?.needsDisplay = true
    }
}

/// Draws the two versions, each on its side of a dividing line.
final class ComparisonRenderer {
    private let queue: MTLCommandQueue, context: CIContext
    private var colours: (look: Look, table: Data)?

    init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        self.queue = queue
        // Colours are left exactly as the movie stores them, so that this shows what will be saved.
        context = CIContext(mtlCommandQueue: queue, options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull(), .cacheIntermediates: false])
    }

    var device: MTLDevice { queue.device }

    /// `divider` is where `after` begins, from 0 at the left to 1 at the right.
    func image(before: ComparisonPicture.Version?, after: ComparisonPicture.Version?, divider: Double, size: CGSize) -> CIImage {
        let screen = CGRect(origin: .zero, size: size)
        var image = CIImage(color: .black).cropped(to: screen)
        guard let before else { return image }
        let split = (size.width * min(1, max(0, divider))).rounded()
        if after == nil || split > 0 { image = fill(before, size).cropped(to: screen).composited(over: image) }
        if let after, split < size.width { image = fill(after, size).cropped(to: CGRect(x: split, y: 0, width: size.width - split, height: size.height)).composited(over: image) }
        return image
    }

    func draw(_ image: CIImage, in drawable: CAMetalDrawable) {
        guard let commands = queue.makeCommandBuffer() else { return }
        let texture = drawable.texture
        let target = CIRenderDestination(width: texture.width, height: texture.height, pixelFormat: .bgra8Unorm, commandBuffer: commands) { texture }
        target.isFlipped = true
        target.colorSpace = nil
        _ = try? context.startTask(toRender: image, to: target)
        commands.present(drawable)
        commands.commit()
    }

    /// For tests, and for saving a still.
    func pixels(_ image: CIImage, width: Int, height: Int) -> Data {
        var data = Data(count: width * height * 4)
        data.withUnsafeMutableBytes { context.render(image, toBitmap: $0.baseAddress!, rowBytes: width * 4, bounds: CGRect(x: 0, y: 0, width: width, height: height), format: .BGRA8, colorSpace: nil) }
        return data
    }

    private func fill(_ version: ComparisonPicture.Version, _ size: CGSize) -> CIImage {
        var image = version.image
        if let crop = version.crop { // measured from the top, where Core Image measures from the bottom
            image = image.cropped(to: CGRect(x: CGFloat(crop.x), y: image.extent.height - CGFloat(crop.y + crop.height), width: CGFloat(crop.width), height: CGFloat(crop.height)))
        }
        image = image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY))
        let extent = image.extent
        guard extent.width > 0, extent.height > 0 else { return image }
        image = apply(version.look, to: image.clampedToExtent())
        let across = size.width / extent.width, down = size.height / extent.height
        return image.transformed(by: CGAffineTransform(scaleX: across, y: down), highQualityDownsample: min(across, down) < 1)
    }

    private func apply(_ look: Look, to image: CIImage) -> CIImage {
        var image = image
        if look.changesColours {
            if colours?.look != look { colours = (look, look.table().withFourthValue) }
            image = image.applyingFilter("CIColorCube", parameters: ["inputCubeDimension": Look.tableSize, "inputCubeData": colours!.table])
        }
        if look.sharpness > 0 {
            let grid = look.sharpeningGrid.map { CGFloat($0) }
            image = image.applyingFilter("CIConvolutionRGB3X3", parameters: ["inputWeights": CIVector(values: grid, count: 9)])
        }
        return image
    }
}

private extension Array where Element == Look.Colour {
    /// Core Image wants red, green, blue and how solid the colour is.
    var withFourthValue: Data {
        var values: [Float] = []
        values.reserveCapacity(count * 4)
        for colour in self { values += [Float(colour.x), Float(colour.y), Float(colour.z), 1] }
        return values.withUnsafeBufferPointer { Data(buffer: $0) }
    }
}

final class ScreenView: MTKView, MTKViewDelegate {
    private static let renderer = ComparisonRenderer()
    private let picture: ComparisonPicture
    var divider = 0.5 { didSet { if divider != oldValue { needsDisplay = true } } }

    init(_ picture: ComparisonPicture) {
        self.picture = picture
        super.init(frame: .zero, device: Self.renderer?.device)
        framebufferOnly = false // Core Image writes to it directly
        enableSetNeedsDisplay = true
        isPaused = true
        colorPixelFormat = .bgra8Unorm
        colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        delegate = self
        picture.screen = self
        setAccessibilityElement(false)
    }
    required init(coder: NSCoder) { fatalError("not used") }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { needsDisplay = true }
    func draw(in view: MTKView) {
        guard let renderer = Self.renderer, let drawable = currentDrawable else { return }
        renderer.draw(renderer.image(before: picture.before, after: picture.after, divider: divider, size: drawableSize), in: drawable)
    }
}
