import SwiftUI
import TapeBridgeKit

/// Trying a few seconds, saving, and what came of it.
struct SavePanel: View {
    @ObservedObject var editor: ClipEditor

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch editor.step {
            case .saving(let fraction, let remaining):
                ProgressView(value: fraction) { Text(fraction.map { "Saving… \(Int($0 * 100))%" } ?? "Getting ready…").monospacedDigit() }
                if let remaining { Note("\(roughDuration(remaining).capitalizedFirst) left. You can keep using this Mac, and close this window.") }
                Button("Cancel", action: editor.cancelSaving)
            case .done(let file):
                Label("Saved “\(file.lastPathComponent)”", systemImage: "checkmark.circle.fill").foregroundStyle(Color.tape).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Compare", action: editor.compareResult).help("Plays the new movie beside the original")
                    Button("Show in Finder") { Finder.show([file]) }
                    Spacer()
                    Button("Keep Editing", action: editor.continueEditing)
                }
            case .failed(let reason):
                Label(reason, systemImage: "exclamationmark.triangle.fill").fixedSize(horizontal: false, vertical: true)
                Button("Back", action: editor.continueEditing)
            case .empty, .opening, .editing: ready
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var ready: some View {
        MenuRow("Save as", selection: $editor.edit.format) { ForEach(ClipEdit.Format.allCases, id: \.self) { Text($0.title).tag($0) } }
        if let file = editor.newFile {
            HStack(alignment: .firstTextBaseline) {
                Note("“\(file.lastPathComponent)” in \(file.deletingLastPathComponent().lastPathComponent)")
                Spacer()
                Button("Change…", action: chooseFolder).accessibilityLabel("Change folder")
            }
        }
        switch editor.trial {
        case .making(let fraction):
            HStack {
                ProgressView(value: fraction) { Text("Making \(editor.trialSeconds) second\(editor.trialSeconds == 1 ? "" : "s")…") }
                Button("Cancel", action: editor.forgetTrial)
            }
        case .failed(let reason): Label(reason, systemImage: "exclamationmark.triangle.fill").font(.callout).fixedSize(horizontal: false, vertical: true)
        case .none, .showing: EmptyView()
        }
        HStack {
            if editor.trial == .showing { Button("End Try", action: editor.forgetTrial) }
            else { Button("Try \(editor.trialSeconds) Second\(editor.trialSeconds == 1 ? "" : "s")", action: editor.tryIt).disabled(!editor.canTry).help("Makes a short piece from here, exactly as it would be saved, and plays it beside the original") }
            Spacer()
            Button("Save New Movie", action: editor.save).buttonStyle(.borderedProminent).keyboardShortcut("s").disabled(!editor.canSave)
        }
        .controlSize(.large)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = editor.newFile?.deletingLastPathComponent()
        panel.prompt = "Save Here"
        if panel.runModal() == .OK { editor.folder = panel.url }
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
