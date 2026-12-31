import Foundation
import TapeBridgeKit

/// Where recordings are saved.
struct RecordingFolder: Equatable {
    static let leastFreeBytes = 1_000_000_000.0

    let url: URL

    init(_ settings: RecordingSettings) {
        url = settings.folder.isEmpty
            ? FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask)[0].appendingPathComponent("TapeBridge", isDirectory: true)
            : URL(fileURLWithPath: settings.folder, isDirectory: true)
    }

    /// Such as "Movies › TapeBridge", without the part everyone's folders share.
    var displayName: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path + "/"
        let path = url.path.hasPrefix(home) ? String(url.path.dropFirst(home.count)) : url.path
        return path.split(separator: "/").filter { $0 != "Volumes" }.joined(separator: " › ")
    }

    /// Nil when macOS can't say.
    var freeBytes: Double? {
        var existing = url
        while !FileManager.default.fileExists(atPath: existing.path), existing.path != "/" { existing.deleteLastPathComponent() }
        let values = try? existing.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage.map(Double.init)
    }

    func create() throws { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
}
