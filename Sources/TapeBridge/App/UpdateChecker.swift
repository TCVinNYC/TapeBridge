import AppKit
import TapeBridgeKit

/// Asks GitHub whether there is a newer version. It never downloads or installs anything: people get a link to the
/// page with the new version. Runs on the main thread.
final class UpdateChecker: ObservableObject {
    enum State: Equatable { case unknown, checking, upToDate, available(Release), failed }
    typealias Fetch = (URL, @escaping (Data?) -> Void) -> Void

    @Published private(set) var state = State.unknown
    /// Whether to ask once a day.
    @Published var isAutomatic: Bool { didSet { preferences.checksForUpdates = isAutomatic } }
    /// A new version nobody has waved away yet.
    @Published private(set) var announced: Release?

    let current: String
    private let repository: String, question: URL?
    private let preferences: Preferences, fetch: Fetch

    /// `repository` is the "owner/name" on GitHub. A copy built without one never asks.
    init(repository: String = Bundle.main.object(forInfoDictionaryKey: "TapeBridgeRepository") as? String ?? "",
         current: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
         preferences: Preferences = Preferences(), fetch: @escaping Fetch = UpdateChecker.askGitHub) {
        self.repository = repository
        self.current = current
        self.preferences = preferences
        self.fetch = fetch
        question = Release.question(about: repository)
        isAutomatic = preferences.checksForUpdates
    }

    var isPossible: Bool { question != nil && AppVersion(current) != nil }

    func checkIfDue(now: Date = Date()) {
        guard isPossible, isAutomatic, now.timeIntervalSince(preferences.lastUpdateCheck ?? .distantPast) >= 24 * 3600 else { return }
        check(now: now)
    }

    func check(now: Date = Date(), finished: @escaping (State) -> Void = { _ in }) {
        guard let question, let current = AppVersion(current), state != .checking else { return }
        state = .checking
        preferences.lastUpdateCheck = now
        fetch(question) { [weak self] answer in
            guard let self else { return }
            if let release = answer.flatMap({ Release(answer: $0, about: self.repository) }) {
                self.state = release.version > current ? .available(release) : .upToDate
                self.announced = release.version > current && self.preferences.dismissedVersion != release.version.description ? release : nil
            } else { self.state = .failed }
            finished(self.state)
        }
    }

    /// Doesn't mention this version again, until someone asks.
    func dismiss() {
        preferences.dismissedVersion = announced?.version.description
        announced = nil
    }

    /// Nothing is sent but the question itself, and nothing is kept.
    private static func askGitHub(_ question: URL, answered: @escaping (Data?) -> Void) {
        var request = URLRequest(url: question, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        // Otherwise macOS adds its own version and the Mac's language.
        request.setValue("update-check", forHTTPHeaderField: "User-Agent")
        request.setValue("en", forHTTPHeaderField: "Accept-Language")
        let session = URLSession(configuration: .ephemeral)
        session.dataTask(with: request) { data, response, _ in
            let answer = (response as? HTTPURLResponse)?.statusCode == 200 ? data : nil
            DispatchQueue.main.async { answered(answer) }
        }.resume()
        session.finishTasksAndInvalidate()
    }
}

extension UpdateChecker {
    /// Checks now, and says what came of it even if there is nothing new.
    func checkAndTell() {
        check { state in
            let alert = NSAlert()
            switch state {
            case .available(let release):
                alert.messageText = "TapeBridge \(release.version) is available"
                alert.informativeText = "You have \(self.current). The new version is on GitHub, with a list of what changed."
                alert.addButton(withTitle: "See What's New")
                alert.addButton(withTitle: "Later")
                if alert.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(release.page) }
                return
            case .failed:
                alert.messageText = "Couldn't check for a new version"
                alert.informativeText = "GitHub didn't answer, or nothing has been published there yet. Try again later."
            case .unknown, .checking, .upToDate:
                alert.messageText = "You have the newest version"
                alert.informativeText = "TapeBridge \(self.current)"
            }
            alert.runModal()
        }
    }
}

private extension Preferences {
    var checksForUpdates: Bool {
        get { store.object(forKey: "updates.automatic") as? Bool ?? true }
        nonmutating set { store.set(newValue, forKey: "updates.automatic") }
    }
    var lastUpdateCheck: Date? {
        get { store.object(forKey: "updates.checked") as? Date }
        nonmutating set { store.set(newValue, forKey: "updates.checked") }
    }
    /// The new version someone was told about and closed.
    var dismissedVersion: String? {
        get { store.string(forKey: "updates.dismissed") }
        nonmutating set { store.set(newValue, forKey: "updates.dismissed") }
    }
}
