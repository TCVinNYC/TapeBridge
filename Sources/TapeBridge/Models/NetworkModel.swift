import CoreVideo
import Metal
import MetalPerformanceShadersGraph
import TapeBridgeKit

/// Runs a downloaded network on this Mac's graphics processor.
final class NetworkModel: PictureModel {
    enum Problem: LocalizedError {
        case noGraphics, failed
        var errorDescription: String? { self == .noGraphics ? "This Mac's graphics processor can't run AI models." : "The AI model stopped working. This Mac may be low on memory." }
    }
    /// Larger pictures are already sharper than these models were made for, and would take all day.
    static let mostPixels = 1280 * 720

    private let queue: MTLCommandQueue, network: MPSGraphExecutable
    private let input: MTLBuffer, output: MTLBuffer
    private let inputData: MPSGraphTensorData, outputData: MPSGraphTensorData
    private let pool: PicturePool

    /// `enlargement` can be anything the network's own scale can be divided down to.
    init(_ network: Network, width: Int, height: Int, enlargement: Int, keepsColours: Bool = true) throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { throw Problem.noGraphics }
        self.queue = queue
        let large = (width: width * enlargement, height: height * enlargement)
        guard let input = device.makeBuffer(length: width * height * 4, options: .storageModeShared),
              let output = device.makeBuffer(length: large.width * large.height * 4, options: .storageModeShared) else { throw Problem.failed }
        self.input = input
        self.output = output
        let shape = [1, height, width, 4].map { NSNumber(value: $0) }, largeShape = [1, large.height, large.width, 4].map { NSNumber(value: $0) }
        inputData = MPSGraphTensorData(input, shape: shape, dataType: .uInt8)
        outputData = MPSGraphTensorData(output, shape: largeShape, dataType: .uInt8)
        pool = try PicturePool(width: large.width, height: large.height)

        let builder = NetworkBuilder(network, width: width, height: height, enlargement: enlargement, keepsColours: keepsColours)
        let settings = MPSGraphCompilationDescriptor()
        settings.optimizationLevel = .level0 // twice as fast here as letting it use the Neural Engine
        self.network = builder.graph.compile(with: MPSGraphDevice(mtlDevice: device), feeds: [builder.input: MPSGraphShapedType(shape: shape, dataType: .uInt8)],
                                             targetTensors: [builder.output], targetOperations: nil, compilationDescriptor: settings)
    }

    func add(_ picture: CVPixelBuffer) throws -> CVPixelBuffer? {
        let bytes = picture.tightBytes()
        guard bytes.count == input.length else { throw Problem.failed }
        bytes.withUnsafeBytes { input.contents().copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
        autoreleasepool { _ = network.run(with: queue, inputs: [inputData], results: [outputData], executionDescriptor: nil) }
        let result = try pool.take()
        result.copyRows(from: UnsafeRawBufferPointer(start: output.contents(), count: output.length))
        return result
    }
}

/// Describes a network, and the steps before and after it, to Metal.
private struct NetworkBuilder {
    #if arch(arm64)
    private static let precision = MPSDataType.float16 // half the memory and about twice the speed
    #else
    private static let precision = MPSDataType.float32
    #endif

    let graph = MPSGraph()
    let input: MPSGraphTensor
    private(set) var output: MPSGraphTensor
    private let weights: ModelWeights

    init(_ network: Network, width: Int, height: Int, enlargement: Int, keepsColours: Bool) {
        weights = network.weights
        input = graph.placeholder(shape: [1, height, width, 4].map { NSNumber(value: $0) }, dataType: .uInt8, name: nil)
        output = input

        // From bytes, blue first, to a layer each of red, green and blue from 0 to 1.
        let numbers = graph.division(graph.cast(input, to: .float32, name: nil), graph.constant(255, dataType: .float32), name: nil)
        let layers = graph.transpose(numbers, permutation: [0, 3, 1, 2], name: nil)
        let original = graph.concatTensors([2, 1, 0].map { graph.sliceTensor(layers, dimension: 1, start: $0, length: 1, name: nil) }, dimension: 1, name: nil)
        let picture = graph.cast(original, to: Self.precision, name: nil)

        let steps: MPSGraphTensor
        switch network.design {
        case .compact(_, let layers): steps = compact(picture, layers: layers)
        case .plksr(let features, let blocks, let last, let wide, _, let hasAttention):
            steps = plksr(picture, features: features, blocks: blocks, last: last, wide: wide, hasAttention: hasAttention, width: width, height: height)
        }
        // Networks only work out what to add to the original, which is repeated to the new size.
        let copies = graph.concatTensors((0..<3).flatMap { colour in Array(repeating: graph.sliceTensor(picture, dimension: 1, start: colour, length: 1, name: nil), count: network.scale * network.scale) }, dimension: 1, name: nil)
        var large = graph.addition(steps, copies, name: nil)
        if network.scale > 1 { large = graph.depth(toSpace2DTensor: large, widthAxis: 3, heightAxis: 2, depthAxis: 1, blockSize: network.scale, usePixelShuffleOrder: true, name: nil) }
        large = graph.cast(large, to: .float32, name: nil)

        large = shrink(large, by: network.scale / enlargement)
        if keepsColours { large = keepColours(of: original, in: large, enlargement: enlargement, width: width, height: height) }

        let bytes = graph.cast(graph.floor(with: graph.addition(graph.multiplication(graph.clamp(large, min: graph.constant(0, dataType: .float32), max: graph.constant(1, dataType: .float32), name: nil),
                                                                                    graph.constant(255, dataType: .float32), name: nil), graph.constant(0.5, dataType: .float32), name: nil), name: nil), to: .uInt8, name: nil)
        let solid = graph.constant(255, shape: [1, 1, height * enlargement, width * enlargement].map { NSNumber(value: $0) }, dataType: .uInt8)
        let ordered = graph.concatTensors([2, 1, 0].map { graph.sliceTensor(bytes, dimension: 1, start: $0, length: 1, name: nil) } + [solid], dimension: 1, name: nil)
        output = graph.transpose(ordered, permutation: [0, 2, 3, 1], name: nil)
    }

    // MARK: The two designs

    private func compact(_ picture: MPSGraphTensor, layers: Int) -> MPSGraphTensor {
        var y = picture
        for i in 0..<layers {
            y = step(y, "body.\(i * 2)")
            y = graph.leakyReLU(with: y, alphaTensor: perChannel("body.\(i * 2 + 1).weight"), name: nil)
        }
        return step(y, "body.\(layers * 2)")
    }

    private func plksr(_ picture: MPSGraphTensor, features: Int, blocks: [Int], last: Int, wide: Int, hasAttention: Bool, width: Int, height: Int) -> MPSGraphTensor {
        var y = step(picture, "feats.0")
        for i in blocks {
            var z = step(mish(step(y, "feats.\(i).channel_mixer.0")), "feats.\(i).channel_mixer.2")
            let looked = step(graph.sliceTensor(z, dimension: 1, start: 0, length: wide, name: nil), "feats.\(i).lk.conv")
            z = graph.concatTensors([looked, graph.sliceTensor(z, dimension: 1, start: wide, length: features - wide, name: nil)], dimension: 1, name: nil)
            if hasAttention { z = graph.multiplication(z, graph.sigmoid(with: step(z, "feats.\(i).attn.f.0"), name: nil), name: nil) }
            z = normalised(step(z, "feats.\(i).refine"), features: features, width: width, height: height)
            z = graph.addition(graph.multiplication(z, perChannel("feats.\(i).norm.weight"), name: nil), perChannel("feats.\(i).norm.bias"), name: nil)
            y = graph.addition(y, z, name: nil)
        }
        return step(y, "feats.\(last)")
    }

    // MARK: Building blocks

    private func constant(_ name: String, _ shape: [Int]) -> MPSGraphTensor {
        let values = weights.tensors[name]!.values // `Network` made sure that it's there
        let data = values.withUnsafeBufferPointer { Data(buffer: $0) }
        return graph.cast(graph.constant(data, shape: shape.map { NSNumber(value: $0) }, dataType: .float32), to: Self.precision, name: nil)
    }
    private func perChannel(_ name: String) -> MPSGraphTensor { constant(name, [1, weights.tensors[name]!.shape[0], 1, 1]) }

    /// One convolution that keeps the picture's size.
    private func step(_ x: MPSGraphTensor, _ name: String) -> MPSGraphTensor {
        let shape = weights.tensors["\(name).weight"]!.shape, edge = shape[3] / 2
        let settings = MPSGraphConvolution2DOpDescriptor(strideInX: 1, strideInY: 1, dilationRateInX: 1, dilationRateInY: 1, groups: 1, paddingLeft: edge, paddingRight: edge,
                                                         paddingTop: edge, paddingBottom: edge, paddingStyle: .explicit, dataLayout: .NCHW, weightsLayout: .OIHW)!
        return graph.addition(graph.convolution2D(x, weights: constant("\(name).weight", shape), descriptor: settings, name: nil), perChannel("\(name).bias"), name: nil)
    }

    private func mish(_ x: MPSGraphTensor) -> MPSGraphTensor {
        let limited = graph.minimum(x, graph.constant(10, dataType: Self.precision), name: nil) // beyond 10 the result is x itself
        let soft = graph.logarithm(with: graph.addition(graph.exponent(with: limited, name: nil), graph.constant(1, dataType: Self.precision), name: nil), name: nil)
        return graph.multiplication(x, graph.tanh(with: soft, name: nil), name: nil)
    }

    /// Group normalisation with four groups.
    private func normalised(_ x: MPSGraphTensor, features: Int, width: Int, height: Int) -> MPSGraphTensor {
        let groups = graph.cast(graph.reshape(x, shape: [1, 4, features / 4, height, width].map { NSNumber(value: $0) }, name: nil), to: .float32, name: nil)
        let mean = graph.mean(of: groups, axes: [2, 3, 4], name: nil), variance = graph.variance(of: groups, axes: [2, 3, 4], name: nil)
        let even = graph.division(graph.subtraction(groups, mean, name: nil), graph.squareRoot(with: graph.addition(variance, graph.constant(1e-5, dataType: .float32), name: nil), name: nil), name: nil)
        return graph.reshape(graph.cast(even, to: Self.precision, name: nil), shape: [1, features, height, width].map { NSNumber(value: $0) }, name: nil)
    }

    private func average(_ x: MPSGraphTensor, across size: Int, step: Int) -> MPSGraphTensor {
        let edge = step == 1 ? size / 2 : 0
        let settings = MPSGraphPooling2DOpDescriptor(kernelWidth: size, kernelHeight: size, strideInX: step, strideInY: step, dilationRateInX: 1, dilationRateInY: 1,
                                                     paddingLeft: edge, paddingRight: edge, paddingTop: edge, paddingBottom: edge, paddingStyle: .explicit, dataLayout: .NCHW)!
        settings.includeZeroPadToAverage = false
        return graph.avgPooling2D(withSourceTensor: x, descriptor: settings, name: nil)
    }

    private func shrink(_ x: MPSGraphTensor, by factor: Int) -> MPSGraphTensor { factor > 1 ? average(x, across: factor, step: factor) : x }

    /// Networks may shift colours a little. Broad areas get their own colours back, while the new detail stays.
    private func keepColours(of original: MPSGraphTensor, in large: MPSGraphTensor, enlargement: Int, width: Int, height: Int) -> MPSGraphTensor {
        var shift = graph.subtraction(original, shrink(large, by: enlargement), name: nil)
        for _ in 0..<3 { shift = average(shift, across: 17, step: 1) }
        if enlargement > 1 {
            shift = graph.resize(shift, size: [height * enlargement, width * enlargement].map { NSNumber(value: $0) }, mode: .bilinear, centerResult: true, alignCorners: false, layout: .NCHW, name: nil)
        }
        return graph.addition(large, shift, name: nil)
    }
}
