import SwiftUI
import TapeBridgeKit

/// Everything for recording a tape. What lies outside that is passed in: a way to improve a movie, and a notice to show on top.
struct RecordView<Notice: View>: View {
    @ObservedObject var capture: CaptureController
    let improve: (URL) -> Void
    @ViewBuilder let notice: Notice
    @State private var viewing = ViewingOptions()

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 12) {
                if !capture.isBusy { notice }
                if let message = capture.message { MessageBanner(message: message, close: capture.dismissMessage) }
                if let movie = capture.saved { SavedBanner(movie: movie, improve: improve, close: capture.dismissSaved) }
                MonitorView(capture: capture, preview: capture.preview, viewing: $viewing)
                TransportBar(capture: capture)
                Divider()
                SaveLocation(capture: capture)
            }
            .padding(16)
            Divider()
            Group {
                if capture.isBusy { RecordingSummary(capture: capture) } else { SettingsSidebar(capture: capture, viewing: $viewing) }
            }
            .frame(width: 350)
        }
        .frame(minWidth: 1000, minHeight: 680)
        .tint(.tape)
        .onChange(of: capture.saved?.url) { movie in
            guard movie != nil else { return }
            NSSound(named: "Glass")?.play()
            NSApp.requestUserAttention(.informationalRequest)
        }
    }
}

private struct MessageBanner: View {
    let message: String, close: () -> Void
    var body: some View {
        Card {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).accessibilityHidden(true)
                Text(message).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                Spacer()
                CloseButton(action: close)
            }
        }
    }
}

private struct SavedBanner: View {
    let movie: SavedMovie, improve: (URL) -> Void, close: () -> Void

    var body: some View {
        Card {
            HStack(spacing: 12) {
                Image(systemName: movie.endedEarly ? "info.circle.fill" : "checkmark.circle.fill")
                    .font(.title2).foregroundStyle(movie.endedEarly ? .orange : Color.tape).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Saved \(files.map { "“\($0.lastPathComponent)”" }.joined(separator: " and "))").fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
                    Text(facts).font(.callout).foregroundStyle(.secondary).monospacedDigit()
                    if let note = movie.note { Text(note).font(.callout).fixedSize(horizontal: false, vertical: true) }
                }
                Spacer()
                if movie.copy == .inProgress { ProgressView().controlSize(.small) }
                Button("Play") { NSWorkspace.shared.open(files.last ?? movie.url) }
                Button("Improve…") { improve(files.last ?? movie.url) }.help("Change the picture, sound or length, as a new file")
                Button("Show in Finder") { Finder.show(files) }
                CloseButton(action: close)
            }
        }
    }

    private var files: [URL] { if case .done(let copy) = movie.copy { return [movie.url, copy] } else { return [movie.url] } }
    private var facts: String {
        [clockTime(movie.seconds), exactSize(movie.bytes), movie.sound, copyStatus].compactMap { $0 }.joined(separator: "  ·  ")
    }
    private var copyStatus: String? {
        switch movie.copy {
        case .none: return nil
        case .inProgress: return "Making the MP4 copy…"
        case .done: return "MP4 copy ready"
        case .failed: return "The MP4 copy couldn't be made"
        }
    }
}
