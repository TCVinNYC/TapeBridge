import XCTest
@testable import TapeBridgeKit

final class USBDeviceTests: XCTestCase {
    private func device(_ vendor: Int, _ product: Int, _ name: String = "", _ classes: Set<Int> = []) -> USBDevice {
        USBDevice(key: "b2-p1", vendor: vendor, product: product, reportedName: name, classes: classes)
    }

    func testKeysMatchTheEngine() {
        XCTAssertEqual(USBDevice.key(location: 0x02144000), "b2-p1.4.4")
        XCTAssertEqual(USBDevice.key(location: 0x02200000), "b2-p2")
    }

    func testAdapters() {
        XCTAssertEqual(device(0x1b71, 0x3002).kind, .adapter)
        XCTAssertEqual(device(0x1f71, 0x3306).kind, .adapter)
        XCTAssertEqual(device(0x534d, 0x2109, "USB Video", [14]).kind, .macVideo)
        XCTAssertEqual(device(0xeb1a, 0x2861).kind, .unsupportedAdapter)
    }

    /// The bus this was first used on: a dock, a phone and no camera.
    func testEverydayDevicesAreNamedAndDismissed() {
        let everyday = [device(0x05e3, 0x0610, "USB2.1 Hub", [9]), device(0x05e3, 0x0749, "USB3.0 Card Reader", [0, 8]),
                        device(0x05ac, 0x12a8, "iPhone", [6]), device(0x0b95, 0x1790, "AX88179B", [2, 10]), device(0x1d5c, 0x7102, "Billboard", [17])]
        XCTAssertTrue(everyday.allSatisfy { $0.kind == .other })
        XCTAssertEqual(everyday.map(\.advice), ["USB hub, part of a dock or monitor", "Disk or card reader", "Apple device", "Network adapter", "Part of a USB-C dock"])
    }

    func testCamerasGetAdviceThatFitsTheirMode() {
        let files = device(0x054c, 0x0010, "Handycam", [8]), streaming = device(0x054c, 0x00c0)
        XCTAssertEqual(files.name, "Sony Handycam")
        XCTAssertTrue(files.canCopyFiles)
        XCTAssertFalse(streaming.canCopyFiles)
        XCTAssertTrue(streaming.advice.contains("USB Streaming"))
        XCTAssertFalse(device(0x04a9, 0x0001).advice.contains("USB Streaming"))
    }
}
