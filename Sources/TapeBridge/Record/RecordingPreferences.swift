import Foundation
import TapeBridgeKit

extension Preferences {
    var settings: RecordingSettings {
        get {
            // Version 4 settings are still readable; see RecordingSettings.init(from:).
            for key in ["settings.v5", "settings.v4"] {
                if let data = store.data(forKey: key), let settings = try? JSONDecoder().decode(RecordingSettings.self, from: data) { return settings }
            }
            return RecordingSettings()
        }
        nonmutating set { store.set(try? JSONEncoder().encode(newValue), forKey: "settings.v5") }
    }
    var tapeName: String {
        get { store.string(forKey: "tape.name") ?? "" }
        nonmutating set { store.set(newValue, forKey: "tape.name") }
    }
    var sourceChoice: SourceChoice {
        get { SourceChoice(rawValue: store.string(forKey: "source.choice") ?? "") ?? .automatic }
        nonmutating set { store.set(newValue.rawValue, forKey: "source.choice") }
    }
    /// The thin blank edges last seen. They come from the player and adapter, so they are usually the same on the next tape.
    var learnedEdges: EdgeTrim? {
        get { store.data(forKey: "edges").flatMap { try? JSONDecoder().decode(EdgeTrim.self, from: $0) } }
        nonmutating set { store.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: "edges") }
    }
    /// Megabits per second measured on this person's own tapes.
    func measuredRate(for goal: RecordingGoal, as type: FileType) -> Double? { store.object(forKey: rateKey(goal, type)) as? Double }
    func setMeasuredRate(_ rate: Double, for goal: RecordingGoal, as type: FileType) { store.set(rate, forKey: rateKey(goal, type)) }
    /// Only an archive comes in several kinds, and MKV was the first.
    private func rateKey(_ goal: RecordingGoal, _ type: FileType) -> String { "rate.\(goal.rawValue)" + (goal == .archive && type != .mkv ? ".\(type.rawValue)" : "") }
}
