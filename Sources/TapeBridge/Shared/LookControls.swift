import SwiftUI
import TapeBridgeKit

/// Colours and sharpness, the same before a recording and after it.
struct LookControls: View {
    @Binding var look: Look
    /// What was worked out from the clip itself, if there is one.
    var suggestion: Look?
    @State private var showsMore = false

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                if let suggestion {
                    Button("Automatic") { look = suggestion }.disabled(suggestion.isNeutral || look == suggestion).help("Corrects colours and light, judging by the whole clip")
                }
                Menu("Ready-made") { ForEach(Look.presets, id: \.name) { preset in Button(preset.name) { look = preset.look } } }.fixedSize()
                Spacer()
                Button("Reset") { look = Look() }.disabled(look.isNeutral)
            }
            row("Brightness", \.brightness)
            row("Contrast", \.contrast)
            row("Colour", \.colour)
            row("Warmth", \.warmth)
            row("Sharpness", \.sharpness, from: 0)
            if showsMore {
                row("Dark parts", \.shadows)
                row("Black", \.blacks)
                row("Tint", \.tint)
            }
            Button(showsMore ? "Fewer Controls" : "More Controls") { showsMore.toggle() }.buttonStyle(.link)
        }
    }

    private func row(_ name: String, _ part: WritableKeyPath<Look, Int>, from lowest: Int = -Look.limit) -> some View {
        let value = look[keyPath: part], range = Double(lowest)...Double(Look.limit)
        let position = Binding<Double>(get: { Double(value) }, set: { look[keyPath: part] = abs($0) < 3 ? 0 : Int($0.rounded()) })
        let inWords = value > 0 && lowest < 0 ? "+\(value)" : "\(value)".replacingOccurrences(of: "-", with: "−")
        return HStack(spacing: 8) {
            Text(name).frame(width: 78, alignment: .leading).accessibilityHidden(true)
            Slider(value: position, in: range)
                .accessibilityLabel(name).accessibilityValue("\(value)")
            Text(inWords).monospacedDigit().foregroundStyle(value == 0 ? .secondary : .primary).frame(width: 40, alignment: .trailing)
        }
    }
}
