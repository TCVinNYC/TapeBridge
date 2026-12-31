import SwiftUI
import TapeBridgeKit

/// The picture from the tape, or what to do to get one.
struct MonitorView: View {
    @ObservedObject var capture: CaptureController
    @ObservedObject var preview: PreviewModel
    @Binding var viewing: ViewingOptions
    @StateObject private var picture = ComparisonPicture()

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12).fill(Color(white: 0.05))
            if let video = capture.macVideo, isShowing {
                MacVideoPreview(session: video.session).clipShape(RoundedRectangle(cornerRadius: 12))
            } else if preview.picture != nil, capture.phase != .waiting {
                ComparisonView(picture: picture, mode: viewing.isComparing && canCompare ? .split : .after)
                    .overlay { if showsCutEdges, let crop = capture.crop { CutEdges(crop: crop, size: (PictureFrame.tapeWidth, capture.settings.frameHeight)) } }
                    .aspectRatio(capture.settings.displayRatio(crop: showsCutEdges ? nil : capture.crop), contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 12)).opacity(isShowing ? 1 : 0.25)
            }
            overlay
        }
        .environment(\.colorScheme, .dark)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onReceive(preview.$picture) { show($0, changes) }
        .onChange(of: changes) { show(preview.picture, $0) }
    }

    private struct Changes: Equatable { var crop: CropRect?, look = Look() }
    private var changes: Changes {
        Changes(crop: showsCutEdges ? nil : capture.crop, look: capture.settings.changesPicture ? capture.settings.look : Look())
    }
    private func show(_ live: LivePicture?, _ changes: Changes) {
        guard let live else { return picture.show(nil) }
        let isChanged = live.cleaned != nil || !changes.look.isNeutral
        picture.show(.init(live.image, crop: changes.crop), after: isChanged ? .init(live.cleaned ?? live.image, crop: changes.crop, look: changes.look) : nil)
    }
    private var showsCutEdges: Bool { viewing.showsCutEdges && capture.crop != nil }
    private var canCompare: Bool { !changes.look.isNeutral || capture.settings.cleansPicture }

    private var isShowing: Bool { capture.phase == .live || capture.isBusy }

    @ViewBuilder private var overlay: some View {
        switch capture.phase {
        case .waiting: ConnectGuide(devices: capture.devices, choice: capture.choice)
        case .connecting:
            VStack(spacing: 12) {
                ProgressView()
                Text(capture.connectionNote ?? "Connecting to \(capture.source?.name ?? "the adapter")…").font(.title3.weight(.medium)).multilineTextAlignment(.center)
                if capture.connectionNote != nil { Text("Trying again automatically.").foregroundStyle(.secondary) }
            }
            .padding(24)
        case .paused:
            VStack(spacing: 12) {
                Text("Preview paused").font(.title3.weight(.medium))
                Button("Resume", action: capture.togglePause).controlSize(.large)
            }
        case .live, .starting, .recording, .saving:
            VStack {
                HStack {
                    StatusPill(capture: capture)
                    Spacer()
                    if !capture.usesMacDevice { cropPill }
                    if canCompare {
                        Button { viewing.isComparing.toggle() } label: { Pill { Label(viewing.isComparing ? "Done Comparing" : "Compare", systemImage: "rectangle.lefthalf.inset.filled") } }
                            .buttonStyle(.plain).help("Slide between the tape's own picture and your changes")
                    }
                }
                Spacer()
                if let hint { Pill { Label(hint, systemImage: "lightbulb") } }
            }
            .padding(14)
        }
    }

    /// Always says whether something is cut off, and shows what.
    @ViewBuilder private var cropPill: some View {
        if let crop = capture.crop {
            let size = (width: PictureFrame.tapeWidth, height: capture.settings.frameHeight)
            Button { viewing.showsCutEdges.toggle() } label: {
                Pill { Label(viewing.showsCutEdges ? "Hide Cut Edges" : capture.settings.changesFile ? "Edges trimmed" : "Edges trimmed in the MP4", systemImage: "crop") }
            }
            .buttonStyle(.plain).help("Cuts \(crop.cutInWords(from: size)). Click to see it.")
        } else { Pill { Label("Whole picture", systemImage: "rectangle.dashed") }.help("Nothing is cut off") }
    }

    /// The single most useful thing to say about the signal.
    private var hint: String? {
        guard !capture.usesMacDevice, capture.phase == .live || capture.phase == .recording else { return nil }
        let findings = capture.findings
        if findings.isBlank {
            return capture.phase == .recording ? "The tape isn't playing right now."
                : "No tape is playing. Press play on the camera itself. If it already is, check the yellow RCA plug, or S-Video if you use that."
        }
        if findings.isClipping { return "The sound is distorting before it reaches the Mac. If the player has a volume control, turn it down." }
        if findings.isSilent { return "There's a picture but no sound. Press play, or check the red and white RCA plugs." }
        if let side = findings.onlySide { return oneSidedHint(side) }
        return nil
    }
    private func oneSidedHint(_ side: Int) -> String {
        let settings = capture.settings, movie = settings.savedSound.mode == .original ? "The MP4" : "The movie"
        switch settings.heardSound.result(onlySide: side) {
        case .onBothSides: return "Sound is on one side only. \(movie) will have it on both."
        case .onOneSide: return "Sound is on one side only."
        case .silent: return "The tape's sound is on the \(side == 0 ? "left" : "right"), so \(movie.lowercased()) would be silent. Choose Automatic channels."
        }
    }
}

private struct StatusPill: View {
    @ObservedObject var capture: CaptureController

    var body: some View {
        Pill {
            HStack(spacing: 8) {
                Circle().fill(colour).frame(width: 8, height: 8)
                switch capture.phase {
                case .recording:
                    Text("Recording")
                    Text(clockTime(capture.recordedSeconds))
                    if capture.recordedBytes > 0 { Text(exactSize(capture.recordedBytes)).foregroundStyle(.white.opacity(0.75)) }
                case .starting: Text("Starting…")
                case .saving: Text("Saving the movie…")
                default: Text("Live, not recording")
                }
                if capture.findings.lostPercent >= 0.5 && capture.phase != .saving {
                    Text(String(format: "%.1f%% of the picture lost", capture.findings.lostPercent)).foregroundStyle(.orange)
                        .help("Plug the adapter straight into the Mac, not through a hub. If it continues, clean the player's heads.")
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var colour: Color {
        switch capture.phase {
        case .recording: return .red
        case .starting, .saving: return .orange
        default: return .tape
        }
    }
}

private struct ConnectGuide: View {
    let devices: ConnectedDevices, choice: SourceChoice

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if case .macDevice = choice {
                Text("The camera you chose isn't connected").font(.title2.weight(.semibold))
                Text("Connect it again, or pick something else under Video from.").foregroundStyle(.secondary)
            } else {
                Text("Connect your camera or VCR").font(.title2.weight(.semibold))
                VStack(alignment: .leading, spacing: 12) {
                    step("cable.connector", "Plug its AV cable (the one with yellow, red and white RCA plugs) into a USB video adapter.")
                    step("laptopcomputer", "Plug the adapter into this Mac.")
                    step("play.circle", "Press play on the tape. The picture appears here by itself.")
                }
                if let device = devices.unusable.first { UnusableDevice(device: device) } else {
                    Note("The camera's own USB port usually can't play a tape on a Mac, so use its AV cable.")
                }
            }
        }
        .frame(maxWidth: 460, alignment: .leading).padding(24)
    }

    private func step(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: symbol).foregroundStyle(Color.tape).frame(width: 22).accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A camera or adapter that is plugged in but can't be recorded, and what to do instead.
struct UnusableDevice: View {
    let device: USBDevice
    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                Label("\(device.name) is connected by USB", systemImage: "video").fontWeight(.semibold)
                Note(device.advice)
                if device.canCopyFiles { CopyClipsButton() }
            }
        }
    }
}

/// Ways to look at the picture. They never change a movie.
struct ViewingOptions: Equatable {
    var isComparing = false
    /// Shows the whole picture, with what is cut off marked.
    var showsCutEdges = false
}
