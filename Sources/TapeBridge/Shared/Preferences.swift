import Foundation

/// What TapeBridge remembers between launches. Each module adds what it needs to remember in an extension of its own.
struct Preferences {
    let store: UserDefaults

    /// Setting TAPEBRIDGE_PREFERENCES to a name keeps a test run away from someone's real settings.
    init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        store = environment["TAPEBRIDGE_PREFERENCES"].flatMap(UserDefaults.init(suiteName:)) ?? .standard
    }
}
