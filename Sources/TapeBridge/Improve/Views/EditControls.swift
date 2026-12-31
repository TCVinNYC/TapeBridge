import SwiftUI
import TapeBridgeKit

/// Everything that can be changed, in the order people usually want it.
struct EditControls: View {
    @ObservedObject var editor: ClipEditor
    let info: ClipInfo
    @Binding var showsCutEdges: Bool
    @State private var isTrimmingByHand = false

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            SettingsSection(title: "Size and detail") {
                UpscalerPicker(editor: editor, models: editor.models)
                if editor.upscaler != .none { upscaling }
            }
            SettingsSection(title: "Colours and sharpness") { LookControls(look: $editor.edit.look, suggestion: editor.findings.look) }
            SettingsSection(title: "Picture") { picture }
            SettingsSection(title: "Sound") { sound }
            SettingsSection(title: "Length") { length }
        }
    }

    // MARK: Upscaling

    @ViewBuilder private var upscaling: some View {
        if editor.sizes.count > 1 {
            MenuRow("New size", selection: $editor.edit.enlargement) { ForEach(editor.sizes, id: \.self) { Text(newSize($0)).tag($0) } }
        } else { Note("New size: \(newSize(editor.edit.enlargement))") }
        if case .model(let id) = editor.upscaler, editor.models.model(id)?.hasStrength == true {
            HStack(spacing: 8) {
                Text("Cleaning").frame(width: 78, alignment: .leading).accessibilityHidden(true)
                Slider(value: Binding(get: { Double(editor.strength) }, set: { editor.strength = Int($0 / 5) * 5 }), in: 0...100)
                    .accessibilityLabel("Cleaning").accessibilityValue("\(editor.strength) percent")
                Text("\(editor.strength)%").monospacedDigit().frame(width: 40, alignment: .trailing)
            }
            Note("Less keeps more of the tape's grain and looks more natural. More is smoother.")
        }
        if editor.upscaler.usesAI {
            Note(editor.estimatedSeconds.map { "Takes \(roughDuration($0)) for this clip on this Mac. " } ?? "")
            Note("AI guesses detail, so look closely at faces and writing. Everything runs on this Mac, and nothing is uploaded.")
        }
    }

    private func newSize(_ times: Int) -> String {
        let crop = editor.edit.crop(of: info), width = crop?.width ?? info.width, height = crop?.height ?? info.height
        return "\(width * times) × \(height * times)" + (times == 1 ? " (same)" : " (\(times)×)")
    }

    // MARK: Picture

    @ViewBuilder private var picture: some View {
        MenuRow("Shape", selection: $editor.edit.shape) { ForEach(PictureShape.allCases, id: \.self) { Text($0.title).tag($0) } }
        HStack {
            Text("Edges").frame(width: 78, alignment: .leading)
            if let edges = editor.findings.edges, edges != editor.edit.trim { Button("Trim Black Edges") { editor.edit.trim = edges } }
            else { Text(editor.edit.trim == EdgeTrim() ? "No black edges found" : "Trimmed").foregroundStyle(.secondary) }
            Spacer()
            Button(isTrimmingByHand ? "Done" : "By Hand") { isTrimmingByHand.toggle() }
        }
        if isTrimmingByHand { TrimControls(trim: $editor.edit.trim, found: editor.findings.edges, pictureWidth: info.width) }
        if let crop = editor.edit.crop(of: info) {
            HStack(alignment: .firstTextBaseline) {
                Note("Cuts \(crop.cutInWords(from: (info.width, info.height))).")
                Spacer()
                Button(showsCutEdges ? "Hide" : "Show") { showsCutEdges.toggle() }.accessibilityLabel(showsCutEdges ? "Hide cut edges" : "Show what is cut off")
            }
        }
        if editor.upscaler != .apple {
            Toggle("Reduce picture noise", isOn: $editor.edit.reducesPictureNoise)
            Note("Smooths the grain in still parts of the picture.")
        }
    }

    // MARK: Sound

    @ViewBuilder private var sound: some View {
        if editor.isListening {
            HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Listening to the whole clip…").foregroundStyle(.secondary) }
        } else if let report = editor.report, !report.isSilent {
            Note(report.finding)
            SoundControls(sound: $editor.edit.sound, isLive: false)
            HStack(spacing: 8) {
                Text("Timing").frame(width: 78, alignment: .leading).accessibilityHidden(true)
                ValueSlider("Sound timing", value: $editor.edit.delayMS, limit: ClipEdit.delayLimitMS, step: 10) { ms in
                    ms == 0 ? "In step" : String(format: "%.2f s %@", Double(abs(ms)) / 1000, ms > 0 ? "later" : "earlier")
                }
            }
            Note("Only for when voices don't match lips. Choose later if you hear words before the lips move.")
        } else { Note("This clip has no sound to change.") }
    }

    // MARK: Length

    @ViewBuilder private var length: some View {
        let from = editor.edit.start(), to = editor.edit.end(of: info)
        HStack {
            Text(editor.edit.changesLength ? "Keeps \(clockTime(from)) to \(clockTime(to))" : "Keeps the whole clip").monospacedDigit()
            Spacer()
            Button("Reset") {
                editor.setStart(nil)
                editor.setEnd(nil)
            }
            .disabled(!editor.edit.changesLength)
        }
        HStack {
            Button("Start Here") { editor.setStart(editor.player.clock.position) }
            Button("End Here") { editor.setEnd(editor.player.clock.position) }
        }
        Note("Or drag the ends of the strip under the picture.")
    }
}
