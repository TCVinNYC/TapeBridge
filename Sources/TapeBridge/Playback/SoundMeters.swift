import SwiftUI
import TapeBridgeKit

/// Changes many times a second, so it lives apart from everything else and only the meters redraw.
final class MeterModel: ObservableObject { @Published var levels = SoundLevels() }

struct SoundMeters: View {
    @ObservedObject var model: MeterModel
    let verdict: String?
    let isDistorting: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("Sound").foregroundStyle(.secondary)
                if let verdict { Text(verdict).fontWeight(.medium).foregroundStyle(isDistorting ? Color.orange : .primary) }
            }
            .font(.callout)
            bar("Left", model.levels.left)
            bar("Right", model.levels.right)
        }
        .frame(maxWidth: .infinity)
    }

    private func bar(_ side: String, _ level: Double) -> some View {
        HStack(spacing: 8) {
            Text(side.prefix(1)).font(.caption.weight(.medium)).foregroundStyle(.secondary).frame(width: 10)
            GeometryReader { area in
                ZStack(alignment: .leading) {
                    Capsule().fill(.quaternary)
                    Capsule().fill(isDistorting ? Color.orange : .tape).frame(width: area.size.width * (level + 60) / 60)
                }
            }
            .frame(height: 8)
        }
        .animation(.linear(duration: 0.15), value: level)
        .accessibilityElement().accessibilityLabel("\(side) sound level")
        .accessibilityValue(level <= -60 ? "Silent" : "\(Int(level)) decibels")
    }
}
