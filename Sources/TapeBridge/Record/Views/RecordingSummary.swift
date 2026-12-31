import SwiftUI
import TapeBridgeKit

/// Takes the place of the settings while recording, so it's clear what was chosen and that it can't change.
struct RecordingSummary: View {
    @ObservedObject var capture: CaptureController

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Label(title, systemImage: "lock.fill").font(.headline).accessibilityAddTraits(.isHeader)
                    Note("Settings are locked until the movie is saved, so nothing can change partway through a tape.")
                }
                ForEach(rows, id: \.label) { row in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.label).font(.callout).foregroundStyle(.secondary)
                        Text(row.value).fontWeight(.medium).fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(18)
        }
    }

    private var title: String {
        switch capture.phase {
        case .starting: return "Starting the recording"
        case .saving: return "Saving the movie"
        default: return "Recording"
        }
    }

    private var picture: String {
        let settings = capture.settings
        let changes = [capture.crop == nil ? nil : "edges trimmed", settings.changesPicture && !settings.look.isNeutral ? "colours changed" : nil, settings.cleansPicture ? "less noise" : nil].compactMap { $0 }
        let place = !changes.isEmpty && !settings.changesFile ? ", only in the MP4" : ""
        return ([settings.widescreen ? "Wide 16:9" : "Standard 4:3"] + (changes.isEmpty ? ["whole picture"] : changes)).joined(separator: ", ") + place
    }

    private var rows: [(label: String, value: String)] {
        let settings = capture.settings
        let source = (label: "Video from", value: capture.source?.name ?? "")
        let ending = (label: "Stops", value: capture.usesMacDevice && settings.stop == .tapeEnds ? StopRule.manual.title : settings.stop.title)
        if capture.usesMacDevice { return [source, ending] }
        return [source,
                ("Made for", settings.goal.title),
                ("Saved as", settings.fileTypes(for: settings.goal)),
                ending,
                ("Picture", picture),
                ("Sound", settings.savedSound.summary)]
    }
}
