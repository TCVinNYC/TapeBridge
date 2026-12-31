import SwiftUI
import TapeBridgeKit

/// Volume choices, the same before a recording and after it.
struct SoundControls: View {
    @Binding var sound: SoundTreatment
    /// While recording, noise is only reduced afterwards, so it can't be heard yet.
    var isLive = true

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            MenuRow("Volume", selection: $sound.mode) { ForEach(SoundMode.allCases, id: \.self) { Text($0.title).tag($0) } }
            if sound.mode == .manual { ValueSlider("Volume change", value: $sound.gainDB, limit: SoundMode.gainLimit, text: decibels) }
            Note(sound.mode.detail)
            if sound.mode != .original {
                MenuRow("Channels", selection: $sound.channels) { ForEach(SoundChannels.allCases, id: \.self) { Text($0.title).tag($0) } }
                if sound.channels.hasBalance { balance }
                Note(sound.channels.detail)
                Toggle("Reduce hiss and hum", isOn: $sound.reducesNoise)
                if sound.reducesNoise { Note("Takes steady background noise down. It can dull music slightly\(isLive ? ", and Listen doesn't include it" : "").") }
            }
        }
    }

    private var balance: some View {
        ValueSlider("Balance", value: $sound.balanceDB, limit: SoundChannels.balanceLimit) { $0 == 0 ? "Centre" : "\($0 < 0 ? "Left" : "Right") +\(abs($0))" }
    }
}
