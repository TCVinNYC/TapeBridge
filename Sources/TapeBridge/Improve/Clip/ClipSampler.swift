import CoreVideo
import TapeBridgeKit

/// Takes a few pictures spread over a whole clip: for the timeline, and to find out what the clip needs.
/// Runs on the main thread.
final class ClipSampler {
    static let count = 12
    private static let atOnce = 4

    private let clip: URL, info: ClipInfo
    private var finished: (([CVPixelBuffer]) -> Void)?
    private var feeds: [Int: PictureFeed] = [:]
    private var pictures = [CVPixelBuffer?](repeating: nil, count: count)
    private var next = 0

    init(_ clip: URL, info: ClipInfo, finished: @escaping ([CVPixelBuffer]) -> Void) {
        self.clip = clip
        self.info = info
        self.finished = finished
        for _ in 0..<Self.atOnce { takeNext() }
    }
    deinit { stop() }

    func stop() {
        finished = nil
        feeds.values.forEach { $0.stop() }
        feeds = [:]
    }

    private func takeNext() {
        guard next < Self.count else {
            if feeds.isEmpty { finished?(pictures.compactMap { $0 }); finished = nil }
            return
        }
        let number = next, moment = info.seconds * (Double(number) + 0.5) / Double(Self.count)
        next += 1
        guard let feed = try? PictureFeed(.pictures(of: clip, from: moment, to: moment + 1.5 / info.rate.value)) else { return takeNext() }
        feeds[number] = feed
        feed.ready = { [weak self] in
            guard let self, let feed = self.feeds.removeValue(forKey: number) else { return }
            self.pictures[number] = feed.take()
            feed.stop()
            self.takeNext()
        }
    }
}

/// What a clip's samples say about it.
struct ClipFindings {
    /// The black around the picture, in the clip's own pixels.
    var edges: EdgeTrim?
    var look = Look()

    init() {}

    /// Takes a moment, so not on the main thread.
    init(_ pictures: [CVPixelBuffer], info: ClipInfo) {
        let frames = pictures.compactMap(\.frame).filter { !$0.isBlank }
        guard let width = frames.first?.width else { return }
        var detector = EdgeDetector()
        frames.forEach { detector.observe($0) }
        var area: CropRect?
        if let found = detector.stable {
            area = found.rect(width: width, height: frames[0].height)
            let scale = Double(info.width) / Double(width) // large clips are looked at in a smaller size
            func original(_ side: Int) -> Int { Int((Double(side) * scale).rounded(.up)) }
            edges = EdgeTrim(top: original(found.top), bottom: original(found.bottom), left: original(found.left), right: original(found.right))
        }
        look = Look.suggested(for: frames.flatMap { $0.colours(in: area, step: max(12, width / 60)) })
    }
}
