import AppKit

/// Light or dark, or whichever the Mac is using.
enum Appearance: String, CaseIterable {
    case automatic, light, dark

    var title: String {
        switch self {
        case .automatic: return "Automatic"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
    fileprivate var forWindows: NSAppearance? {
        switch self {
        case .automatic: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

/// Remembers the choice and applies it to every window.
final class AppearanceSetting: ObservableObject {
    @Published var choice: Appearance {
        didSet {
            preferences.appearance = choice
            apply()
        }
    }
    private let preferences: Preferences

    init(preferences: Preferences = Preferences()) {
        self.preferences = preferences
        choice = preferences.appearance
    }

    func apply() { NSApp?.appearance = choice.forWindows }
}

private extension Preferences {
    var appearance: Appearance {
        get { Appearance(rawValue: store.string(forKey: "appearance") ?? "") ?? .automatic }
        nonmutating set { store.set(newValue.rawValue, forKey: "appearance") }
    }
}
