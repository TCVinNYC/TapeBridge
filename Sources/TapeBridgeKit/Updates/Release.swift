import Foundation

/// A version number such as 0.8 or v1.2.3. Missing parts count as zero.
public struct AppVersion: Comparable, CustomStringConvertible {
    private let parts: [Int]

    /// Nil for anything else, such as a beta, which nobody should be sent to by accident.
    public init?(_ text: String) {
        let numbers = text.trimmingCharacters(in: CharacterSet(charactersIn: "vV")).split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard (1...4).contains(numbers.count), numbers.allSatisfy({ $0 != nil && $0! >= 0 }) else { return nil }
        var parts = numbers.compactMap { $0 }
        while parts.count > 1, parts.last == 0 { parts.removeLast() }
        self.parts = parts
    }

    public static func < (a: AppVersion, b: AppVersion) -> Bool { a.parts.lexicographicallyPrecedes(b.parts) }
    public var description: String { (parts.count == 1 ? parts + [0] : parts).map(String.init).joined(separator: ".") }
}

/// The newest published version of the app, as GitHub describes it.
public struct Release: Equatable {
    public let version: AppVersion
    /// Where people can read about it and download it.
    public let page: URL

    /// Asks for the newest version of a repository named like "owner/name". Nil if that isn't a name GitHub could have.
    public static func question(about repository: String) -> URL? {
        let names = repository.split(separator: "/", omittingEmptySubsequences: false)
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.")
        guard names.count == 2, names.allSatisfy({ !$0.isEmpty && $0.unicodeScalars.allSatisfy(allowed.contains) }) else { return nil }
        return URL(string: "https://api.github.com/repos/\(repository)/releases/latest")
    }

    /// Reads GitHub's answer. Nil if it isn't one, or if it leads somewhere other than that repository.
    public init?(answer: Data, about repository: String) {
        struct Answer: Decodable { let tag_name: String, html_url: String }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: answer), let version = AppVersion(answer.tag_name), let page = URL(string: answer.html_url),
              page.scheme == "https", page.host == "github.com", page.path.lowercased().hasPrefix("/\(repository.lowercased())/releases/") else { return nil }
        self.version = version
        self.page = page
    }
}
