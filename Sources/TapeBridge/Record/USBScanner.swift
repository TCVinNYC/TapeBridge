import Foundation
import IOKit
import TapeBridgeKit

/// Reads the list of connected USB devices from macOS. It opens none of them.
enum USBScanner {
    static func connectedDevices() -> [USBDevice] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"), &iterator) == KERN_SUCCESS else { return [] }
        return entries(of: iterator).compactMap(device).sorted { $0.key < $1.key }
    }

    private static func device(_ entry: io_registry_entry_t) -> USBDevice? {
        defer { IOObjectRelease(entry) }
        guard let vendor = property("idVendor", of: entry) as? Int,
              let product = property("idProduct", of: entry) as? Int,
              let location = property("locationID", of: entry) as? Int else { return nil }
        let name = (property("kUSBProductString", of: entry) ?? property("USB Product Name", of: entry)) as? String ?? ""
        var classes = interfaceClasses(of: entry)
        if let own = property("bDeviceClass", of: entry) as? Int { classes.insert(own) }
        return USBDevice(key: USBDevice.key(location: location), vendor: vendor, product: product,
                         reportedName: name.trimmingCharacters(in: .whitespaces), classes: classes)
    }

    private static func interfaceClasses(of device: io_registry_entry_t) -> Set<Int> {
        var iterator: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(device, kIOServicePlane, &iterator) == KERN_SUCCESS else { return [] }
        return Set(entries(of: iterator).compactMap { child in
            defer { IOObjectRelease(child) }
            return property("bInterfaceClass", of: child) as? Int
        })
    }

    private static func entries(of iterator: io_iterator_t) -> [io_registry_entry_t] {
        defer { IOObjectRelease(iterator) }
        return Array(sequence(state: iterator) { iterator in
            let next = IOIteratorNext(iterator)
            return next == 0 ? nil : next
        })
    }

    private static func property(_ name: String, of entry: io_registry_entry_t) -> Any? {
        IORegistryEntryCreateCFProperty(entry, name as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }
}
