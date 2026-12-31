import SwiftUI
import TapeBridgeKit

struct TransportBar: View {
    @ObservedObject var capture: CaptureController

    var body: some View {
        HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Tape name").font(.callout).foregroundStyle(.secondary)
                TextField("Tape name", text: Binding(get: { capture.tapeName }, set: capture.rename), prompt: Text("Christmas 1994")).labelsHidden()
                    .textFieldStyle(.roundedBorder).controlSize(.large).disabled(capture.isBusy)
            }
            .frame(maxWidth: 240)
            SoundMeters(model: capture.meters, verdict: verdict, isDistorting: capture.findings.isClipping)
            if !capture.usesMacDevice { listenButton }
            recordButton
        }
    }

    private var verdict: String? {
        guard !capture.usesMacDevice, capture.phase == .live || capture.phase == .recording else { return nil }
        return capture.findings.soundInWords
    }

    private var listenButton: some View {
        Toggle(isOn: Binding(get: { capture.isListening }, set: capture.setListening)) {
            Label("Listen", systemImage: capture.isListening ? "speaker.wave.2.fill" : "speaker.slash").frame(height: 24)
        }
        .toggleStyle(.button).controlSize(.large)
        .help("Hear the tape through this Mac at about the volume it will be saved. This never changes the recording.")
    }

    private var recordButton: some View {
        Button { capture.phase == .recording ? capture.stopRecording() : capture.startRecording() } label: {
            HStack(spacing: 8) {
                switch capture.phase {
                case .recording: Image(systemName: "stop.fill"); Text("Stop")
                case .starting: ProgressView().controlSize(.small); Text("Starting")
                case .saving: ProgressView().controlSize(.small); Text("Saving")
                default: Image(systemName: "record.circle"); Text("Record")
                }
            }
            .font(.title3.weight(.semibold)).frame(width: 120, height: 34)
        }
        .buttonStyle(.borderedProminent).tint(.red).controlSize(.large)
        .disabled(!(capture.canRecord || capture.phase == .recording))
    }
}

/// Says where the movie goes before there is one.
struct SaveLocation: View {
    @ObservedObject var capture: CaptureController

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "folder").foregroundStyle(Color.tape).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(capture.isBusy ? "Saving" : "Saves") as \(names)").fontWeight(.medium).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Text("In \(capture.folder.displayName)").font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).help(capture.folder.url.path)
                if capture.isNameTaken { Text("That name is taken, so this gets a number. Nothing is replaced.").font(.callout).foregroundStyle(.secondary) }
                if let room { Text(room).font(.callout).foregroundStyle(capture.isShortOfRoom ? Color.orange : .secondary).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer()
            Picker("File name", selection: capture.binding(\.nameStamp)) { ForEach(NameStamp.allCases, id: \.self) { Text($0.title).tag($0) } }
                .labelsHidden().fixedSize().disabled(capture.isBusy).help("What the file is called")
            Button("Change Folder…", action: chooseFolder).disabled(capture.isBusy)
            Button("Open Folder") { Finder.open(capture.folder) }
        }
    }

    private var names: String {
        let movie = capture.movieURL, name = "“\(movie.lastPathComponent)”"
        guard !capture.usesMacDevice, capture.settings.makesMP4Copy else { return name }
        return "\(name) and “\(movie.deletingPathExtension().lastPathComponent).mp4”"
    }

    private var room: String? {
        guard !capture.usesMacDevice, let hours = capture.hoursOfRoom else { return nil }
        let amount = hours < 1 ? "less than an hour" : hours < 1.5 ? "about an hour" : hours > 999 ? "over 1000 hours" : "about \(Int(hours.rounded())) hours"
        return "Room for \(amount) at this quality" + (capture.isShortOfRoom ? ". That may not be enough, so free some up first." : "")
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = capture.folder.url
        panel.prompt = "Save Here"
        if panel.runModal() == .OK, let url = panel.url { capture.update { $0.folder = url.path } }
    }
}
