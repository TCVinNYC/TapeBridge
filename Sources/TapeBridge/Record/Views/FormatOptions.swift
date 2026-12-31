import SwiftUI
import TapeBridgeKit

/// The choices behind the Custom goal.
struct FormatOptions: View {
    @Binding var format: OutputFormat

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            MenuRow("File type", selection: Binding(get: { format.normalized.fileType }, set: { format.change(to: $0) })) { ForEach(FileType.allCases, id: \.self) { Text($0.title).tag($0) } }
            Note(format.normalized.fileType.detail)
            MenuRow("Format", selection: $format.codec) { ForEach(Codec.allCases.filter { $0.fileTypes.contains(format.normalized.fileType) }, id: \.self) { Text($0.title).tag($0) } }
            if format.codec == .prores {
                MenuRow("Quality", selection: $format.proresProfile) {
                    Text("LT").tag(1)
                    Text("Standard").tag(2)
                    Text("HQ").tag(3)
                }
            }
            if !format.codec.isMaster { movieOptions }
        }
    }

    @ViewBuilder private var movieOptions: some View {
        MenuRow("Size", selection: $format.resolution) { ForEach(OutputSize.allCases, id: \.self) { Text($0.title).tag($0) } }
        MenuRow("Motion", selection: $format.smoothMotion) {
            Text("Smooth, like TV").tag(true)
            Text("Half the frames").tag(false)
        }
        if !format.codec.isHardware {
            MenuRow("Aim for", selection: $format.useBitrate) {
                Text("Steady quality").tag(false)
                Text("Predictable size").tag(true)
            }
        }
        if format.normalized.useBitrate {
            MenuRow("Video", selection: $format.videoKbps) {
                ForEach([1, 2, 3, 4, 6, 8, 12, 16, 24, 40], id: \.self) { Text("\($0) Mbps").tag($0 * 1000) }
            }
        } else {
            MenuRow("Quality", selection: $format.crf) {
                ForEach([(12, "Highest"), (15, "Very high"), (18, "High"), (20, "Good"), (23, "Balanced"), (28, "Small file")], id: \.0) { Text($0.1).tag($0.0) }
            }
        }
        MenuRow("Sound", selection: $format.audioKbps) { ForEach([96, 128, 192, 256, 320], id: \.self) { Text("\($0) kbps").tag($0) } }
    }
}
