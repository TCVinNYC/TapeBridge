/// A USB device described in words a person recognises, not a pair of hex numbers.
public struct USBDevice: Equatable, Identifiable {
    public enum Kind: Equatable { case adapter, macVideo, unsupportedAdapter, camera, other }

    /// Bus and port, such as "b2-p1.4". The capture engine uses the same key.
    public let key: String
    public let vendor: Int, product: Int
    public let reportedName: String
    /// USB class codes of the device and its interfaces.
    public let classes: Set<Int>
    public var id: String { key }

    public init(key: String, vendor: Int, product: Int, reportedName: String, classes: Set<Int>) {
        self.key = key
        self.vendor = vendor
        self.product = product
        self.reportedName = reportedName
        self.classes = classes
    }

    private enum Class { static let network = 2, photo = 6, storage = 8, hub = 9, video = 14, billboard = 17 }
    private static let sony = 0x054c, apple = 0x05ac
    private static let cameraMakers = [sony: "Sony", 0x04a9: "Canon", 0x04da: "Panasonic", 0x04f1: "JVC", 0x04b0: "Nikon",
                                       0x04cb: "Fujifilm", 0x07b4: "Olympus", 0x0a17: "Pentax", 0x040a: "Kodak", 0x2672: "GoPro"]
    private static let unsupportedChips = [0x05e1: "Syntek STK1160", 0xeb1a: "Empia EM28xx", 0x1c88: "Somagic", 0x2040: "Hauppauge"]

    public var kind: Kind {
        if (vendor == 0x1b71 && product == 0x3002) || (vendor == 0x1f71 && [0x3301, 0x3306].contains(product)) { return .adapter }
        if classes.contains(Class.video) { return .macVideo }
        if Self.unsupportedChips[vendor] != nil { return .unsupportedAdapter }
        if Self.cameraMakers[vendor] != nil { return .camera }
        return .other
    }

    public var name: String {
        switch kind {
        case .adapter: return "EasyCAP adapter"
        case .unsupportedAdapter: return "Capture adapter (\(Self.unsupportedChips[vendor] ?? "unknown chip"))"
        case .camera:
            let maker = Self.cameraMakers[vendor] ?? ""
            if reportedName.isEmpty { return "\(maker) camera" }
            return reportedName.localizedCaseInsensitiveContains(maker) ? reportedName : "\(maker) \(reportedName)"
        case .macVideo, .other: return reportedName.isEmpty ? "Unnamed USB device" : reportedName
        }
    }

    public var advice: String {
        switch kind {
        case .adapter: return "Ready to record"
        case .macVideo: return "Works through macOS"
        case .unsupportedAdapter: return "TapeBridge can't read this chip. It works with EasyCAP adapters that use the USBTV007 chip, and with adapters sold as driver-free (UVC)."
        case .camera:
            if canCopyFiles { return "Connected for copying files, not for playing tapes. Clips on its card or disk can be copied without recording. For a tape, use the camera's AV cable and an adapter." }
            if vendor == Self.sony { return "This looks like Sony's USB Streaming. It needs Sony's own driver, which current Macs can't run. For the tape, use the camera's AV cable and an adapter. The picture is better too." }
            return "This connection isn't sending video a Mac can read. Use the camera's AV cable and an adapter instead."
        case .other: return whatItIs
        }
    }

    public var canCopyFiles: Bool { kind == .camera && (classes.contains(Class.storage) || classes.contains(Class.photo)) }

    private var whatItIs: String {
        if classes.contains(Class.hub) { return "USB hub, part of a dock or monitor" }
        if vendor == Self.apple { return "Apple device" }
        if classes.contains(Class.storage) { return "Disk or card reader" }
        if classes.contains(Class.network) { return "Network adapter" }
        if classes.contains(Class.billboard) { return "Part of a USB-C dock" }
        return "Not a video source"
    }

    /// 0x02144000 becomes b2-p1.4.4: the top byte is the bus, then each hex digit is a port.
    public static func key(location: Int) -> String {
        let ports = stride(from: 20, through: 0, by: -4).map { (location >> $0) & 15 }.prefix { $0 != 0 }
        return "b\((location >> 24) & 255)-p" + ports.map(String.init).joined(separator: ".")
    }
}
