import Foundation

/// Names for new movies. A name that is taken gets a number, so nothing is ever replaced.
public enum FileNaming {
    /// "Christmas 1994", then "Christmas 1994 2" and so on. `isNumbered` says the plain name was taken.
    public static func next(in folder: URL, name: String, fileExtension: String, stamp: NameStamp = .none, date: Date = Date(),
                            exists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) -> (url: URL, isNumbered: Bool) {
        let base = [cleaned(name), stamp.text(for: date)].compactMap { $0 }.joined(separator: " ")
        for number in 1... {
            let stem = number == 1 ? base : "\(base) \(number)"
            // A master and its MP4 copy share a name, so every kind must be free.
            let taken = Set(["mp4", "mov", "mkv", fileExtension]).contains { exists(folder.appendingPathComponent("\(stem).\($0)").path) }
            if !taken { return (folder.appendingPathComponent("\(stem).\(fileExtension)"), number > 1) }
        }
        fatalError("unreachable")
    }

    private static func cleaned(_ name: String) -> String {
        let banned = CharacterSet(charactersIn: "/:\\").union(.controlCharacters)
        let safe = name.components(separatedBy: banned).joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines).drop { $0 == "." }
        return safe.isEmpty ? "Tape" : String(safe.prefix(120))
    }
}

private extension NameStamp {
    /// Year first, so files sort by date. No colons, which file names can't have.
    func text(for date: Date) -> String? {
        guard self != .none else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = self == .date ? "yyyy-MM-dd" : "yyyy-MM-dd HH.mm"
        return formatter.string(from: date)
    }
}

/// What is added to a tape's name, so files sort and stay apart.
public enum NameStamp: String, Codable, CaseIterable {
    case none, date, dateAndTime

    public var title: String {
        switch self {
        case .none: return "Tape name only"
        case .date: return "Add today's date"
        case .dateAndTime: return "Add date and time"
        }
    }
}
