import SwiftUI
import TapeBridgeKit
import UniformTypeIdentifiers

/// Improves any finished clip, from TapeBridge or from anywhere else.
struct ImproveWindow: View {
    static let id = "improve"
    @ObservedObject var editor: ClipEditor
    @State private var showsCutEdges = false

    var body: some View {
        Group {
            if let info = editor.info {
                HStack(spacing: 0) {
                    VStack(spacing: 12) {
                        header(info)
                        ClipStage(editor: editor, player: editor.player, info: info, showsCutEdges: showsCutEdges)
                    }
                    .padding(16)
                    Divider()
                    VStack(spacing: 0) {
                        ScrollView { EditControls(editor: editor, info: info, showsCutEdges: $showsCutEdges).padding(18) }.disabled(!editor.isReady)
                        Divider()
                        SavePanel(editor: editor).padding(18)
                    }
                    .frame(width: 350)
                }
            } else { invitation }
        }
        .frame(minWidth: 1000, minHeight: 680).tint(.tape)
        .dropDestination(for: URL.self) { files, _ in
            guard let file = files.first, !editor.isSaving else { return false }
            editor.open(file)
            return true
        }
        .onChange(of: editor.step) { step in
            guard case .done = step else { return }
            NSSound(named: "Glass")?.play()
            NSApp.requestUserAttention(.informationalRequest)
        }
        .onDisappear { if !editor.isSaving { editor.close() } }
    }

    private func header(_ info: ClipInfo) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "film").font(.title2).foregroundStyle(Color.tape).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(editor.clip?.lastPathComponent ?? "").font(.headline).lineLimit(1).truncationMode(.middle)
                Text("\(clockTime(info.seconds))  ·  \(info.summary)").font(.callout).foregroundStyle(.secondary).monospacedDigit()
            }
            Spacer()
            Button("Open Another…", action: choose).disabled(editor.isSaving)
        }
    }

    private var invitation: some View {
        VStack(spacing: 14) {
            if editor.step == .opening { ProgressView("Opening…") } else {
                Image(systemName: "film.stack").font(.system(size: 44)).foregroundStyle(Color.tape).accessibilityHidden(true)
                Text("Drop a video here").font(.title2.weight(.semibold))
                Text("MP4, MOV, MKV, AVI, DV, MPEG, WMV and most others. Your original always stays as it is.").foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button("Choose a Video…", action: choose).controlSize(.large).keyboardShortcut(.defaultAction)
                if let problem = editor.problem {
                    Card { Label(problem, systemImage: "exclamationmark.triangle.fill").fixedSize(horizontal: false, vertical: true) }.frame(maxWidth: 460).padding(.top, 10)
                }
            }
        }
        .padding(40).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func choose() {
        let panel = NSOpenPanel()
        // macOS doesn't know that all of these are videos.
        let others = ["mkv", "webm", "vob", "dv", "wmv", "flv", "mts", "m2ts", "ts", "mpg", "mod", "tod", "ogv", "rm"]
        panel.allowedContentTypes = [.movie, .video, .avi, .mpeg, .mpeg2Video] + others.compactMap { UTType(filenameExtension: $0) }
        panel.directoryURL = editor.clip?.deletingLastPathComponent()
        if panel.runModal() == .OK, let url = panel.url { editor.open(url) }
    }
}
