import SwiftUI
import TapeBridgeKit

/// The clip as it is and as it will be, with everything needed to play and compare it.
struct ClipStage: View {
    @ObservedObject var editor: ClipEditor
    @ObservedObject var player: ClipPlayer
    let info: ClipInfo, showsCutEdges: Bool
    @State private var mode = ComparisonView.Mode.split

    var body: some View {
        VStack(spacing: 12) {
            monitor
            Timeline(editor: editor, clock: player.clock, info: info)
            controls
        }
    }

    // MARK: The picture

    private var monitor: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12).fill(Color(white: 0.05))
            ComparisonView(picture: player.picture, mode: player.picture.after == nil ? .after : mode)
                .overlay { if let cut { CutEdges(crop: cut, size: (info.width, info.height)) } }
                .aspectRatio(shownEdit.displayRatio(of: info), contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 12))
            VStack {
                if let status { Pill { HStack(spacing: 8) { if isImproving { ProgressView().controlSize(.small) }; Text(status) } } }
                Spacer()
            }
            .padding(14)
        }
        .environment(\.colorScheme, .dark)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { player.showsCutEdges = showsCutEdges }
        .onChange(of: showsCutEdges) { player.showsCutEdges = $0 }
    }

    /// The part to mark on the whole picture, while that is asked for.
    private var cut: CropRect? { showsCutEdges && player.trial == nil ? editor.edit.crop(of: info) : nil }
    private var shownEdit: ClipEdit {
        var edit = editor.edit
        if cut != nil { edit.trim = EdgeTrim() }
        return edit
    }

    private var isImproving: Bool { editor.still == .working && player.trial == nil && !player.isPlaying }

    /// What the picture on screen does and doesn't show.
    private var status: String? {
        if player.trial != nil { return editor.isTrying ? "This is exactly how it will be saved" : "The new movie beside the original" }
        guard editor.upscaler.usesAI else { return nil }
        if player.isPlaying { return "AI isn't shown while playing. Pause, or try a few seconds." }
        switch editor.still {
        case .working: return "Improving this picture…"
        case .failed(let reason): return reason
        case .none, .showing: return nil
        }
    }

    // MARK: Playing

    private var controls: some View {
        HStack(spacing: 14) {
            HStack(spacing: 4) {
                button("Previous picture", "backward.frame.fill") { player.stepPicture(-1) }.keyboardShortcut(.leftArrow, modifiers: [])
                button(player.isPlaying ? "Pause" : "Play", player.isPlaying ? "pause.fill" : "play.fill", size: .title2, action: player.togglePlaying).keyboardShortcut(.space, modifiers: [])
                button("Next picture", "forward.frame.fill") { player.stepPicture(1) }.keyboardShortcut(.rightArrow, modifiers: [])
            }
            PlaybackTime(clock: player.clock, total: info.seconds)
            Picker("Show", selection: $mode) {
                Text("Before").tag(ComparisonView.Mode.before)
                Text("Slider").tag(ComparisonView.Mode.split)
                Text("After").tag(ComparisonView.Mode.after)
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
            .help("Before also plays the original sound. Slider and After play the new sound.")
            .onChange(of: mode) { player.hearing = $0 == .before ? .before : .after }
            if info.soundCodec != nil {
                SoundMeters(model: player.meters, verdict: mode == .before ? "As it was" : "As it will be", isDistorting: false).opacity(player.isPlaying ? 1 : 0.5)
                button(player.isMuted ? "Unmute" : "Mute", player.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill") { player.isMuted.toggle() }
                    .help("Only for listening here. The saved movie keeps its sound.").keyboardShortcut("m", modifiers: [])
            } else { Spacer() }
        }
    }

    private func button(_ name: String, _ symbol: String, size: Font = .title3, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(size).frame(width: 34, height: 34).contentShape(Rectangle()) }
            .buttonStyle(.borderless).accessibilityLabel(name).help(name)
    }
}

private struct PlaybackTime: View {
    @ObservedObject var clock: PlaybackClock
    let total: Double
    var body: some View {
        Text("\(clockTime(clock.position)) / \(clockTime(total))").monospacedDigit().foregroundStyle(.secondary).fixedSize()
    }
}
