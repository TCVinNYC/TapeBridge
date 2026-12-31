import AVFoundation
import TapeBridgeKit

/// Where the video is coming from right now.
enum VideoSource: Equatable {
    case adapter(USBDevice), macDevice(AVCaptureDevice), simulated

    var name: String {
        switch self {
        case .adapter(let device): return device.name
        case .macDevice(let device): return device.localizedName
        case .simulated: return "Simulated tape"
        }
    }
}

/// Everything plugged in that could matter, and which of it to record from.
struct ConnectedDevices: Equatable {
    private(set) var usb: [USBDevice] = []
    private(set) var cameras: [AVCaptureDevice] = []
    /// The device plugged in most recently since the app opened.
    private(set) var newest: USBDevice?
    private var hasLooked = false

    var adapters: [USBDevice] { usb.filter { $0.kind == .adapter } }
    /// Things people reasonably expect to work, but which can't.
    var unusable: [USBDevice] { usb.filter { $0.kind == .camera || $0.kind == .unsupportedAdapter } }
    var unrelated: [USBDevice] { usb.filter { $0.kind == .other } }

    /// Returns true if something was plugged in or removed.
    mutating func refresh() -> Bool {
        let before = self
        usb = USBScanner.connectedDevices()
        cameras = MacVideoSource.cameras()
        if hasLooked, let added = usb.first(where: { !before.usb.contains($0) && $0.kind != .other }) { newest = added }
        if let newest, !usb.contains(newest) { self.newest = nil }
        hasLooked = true
        return usb != before.usb || cameras != before.cameras
    }

    func source(for choice: SourceChoice) -> VideoSource? {
        switch choice {
        case .simulated: return .simulated
        case .macDevice(let id): return cameras.first { $0.uniqueID == id }.map(VideoSource.macDevice)
        // An adapter's key is the port it's in, so fall back to any adapter if it has moved.
        case .adapter(let key): return adapters.first { $0.key == key }.map(VideoSource.adapter) ?? source(for: .automatic)
        case .automatic:
            return adapters.first.map(VideoSource.adapter) ?? cameras.first(where: MacVideoSource.isCaptureStick).map(VideoSource.macDevice)
        }
    }
}

/// Which source the person picked. Stored as text.
enum SourceChoice: Equatable, RawRepresentable {
    case automatic, adapter(key: String), macDevice(id: String), simulated

    init?(rawValue: String) {
        switch rawValue {
        case "auto": self = .automatic
        case "simulated": self = .simulated
        case _ where rawValue.hasPrefix("av:"): self = .macDevice(id: String(rawValue.dropFirst(3)))
        case _ where rawValue.hasPrefix("b"): self = .adapter(key: rawValue)
        default: return nil
        }
    }
    var rawValue: String {
        switch self {
        case .automatic: return "auto"
        case .simulated: return "simulated"
        case .macDevice(let id): return "av:" + id
        case .adapter(let key): return key
        }
    }
}
