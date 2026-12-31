import AVFoundation
import SwiftUI
import TapeBridgeKit

struct SettingsSidebar: View {
    @ObservedObject var capture: CaptureController
    @Binding var viewing: ViewingOptions
    @State private var isFixingPicture = false
    @State private var isChangingLook = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                SourceCard(capture: capture)
                if capture.usesMacDevice {
                    macDevice
                    stopping
                } else {
                    goals
                    stopping
                    picture
                    if capture.settings.changesPicture { look }
                    sound
                    pictureProblems
                }
            }
            .padding(18)
        }
    }

    // MARK: What it's for

    private var goals: some View {
        SettingsSection(title: "What is this recording for?", trailing: sizeBasis) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(RecordingGoal.allCases) { goal in
                    goalRow(goal)
                    if goal == capture.settings.goal { goalOptions.padding(.leading, 9).padding(.bottom, 6) }
                }
            }
        }
    }

    /// What can be chosen about the files of the chosen goal.
    @ViewBuilder private var goalOptions: some View {
        let settings = capture.settings
        if settings.goal == .archive {
            MenuRow("File type", selection: capture.binding(\.archiveType)) { ForEach(FileType.allCases, id: \.self) { Text($0.archiveTitle).tag($0) } }
            Note(settings.archiveType.archiveDetail)
        }
        if settings.goal == .custom { FormatOptions(format: capture.binding(\.custom)) }
        if settings.canStayOriginal {
            Toggle(settings.goal == .archive ? "Include my picture and sound changes" : "Include my picture changes", isOn: capture.binding(\.includesChanges))
            Note(settings.changesFile ? "The edges, colours\(settings.goal == .archive ? ", noise and sound" : " and noise") you choose below are saved into this file for good."
                 : settings.makesMP4Copy ? "This file stays as the tape is. What you change below only goes into the MP4." : "This file stays as the tape is, whatever you change below.")
        }
        if settings.offersMP4Copy(for: settings.goal) { Toggle("Also save an MP4, which plays anywhere", isOn: capture.binding(\.alsoMakeMP4)) }
    }

    private var sizeBasis: String { if case .after = capture.settings.stop { return "whole tape" } else { return "per hour" } }

    private func goalRow(_ goal: RecordingGoal) -> some View {
        let isChosen = capture.settings.goal == goal
        return Button { capture.update { $0.goal = goal } } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: goal.symbol).font(.title3).foregroundStyle(Color.tape).frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        Text(goal.title).fontWeight(.semibold).fixedSize()
                        Spacer(minLength: 4)
                        Text("\(capture.settings.fileTypes(for: goal))  \(capture.estimate(for: goal).text)").font(.callout).monospacedDigit().foregroundStyle(.secondary).fixedSize()
                    }
                    Note(goal.detail)
                }
            }
            .padding(9).contentShape(Rectangle())
            .background(isChosen ? Color.tape.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain).accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private var macDevice: some View {
        SettingsSection(title: "Format") {
            Note("\(capture.source?.name ?? "This device") is recorded in its own format, as a MOV file.")
            MenuRow("Sound from", selection: Binding(get: { capture.microphoneID }, set: capture.chooseMicrophone)) {
                Text("Automatic").tag("")
                Text("No sound").tag("none")
                ForEach(MacVideoSource.microphones(), id: \.uniqueID) { Text($0.localizedName).tag($0.uniqueID) }
            }
        }
    }

    // MARK: Stopping

    private var stopping: some View {
        SettingsSection(title: "Stop recording") {
            Picker("Stop recording", selection: stopRule) {
                ForEach(StopRule.choices.filter { !capture.usesMacDevice || $0 != .tapeEnds }, id: \.self) { Text($0.title).tag($0) }
            }
            .labelsHidden()
            Note(capture.usesMacDevice ? "You can press Stop at any time. This device can't tell when a tape has ended." : capture.settings.stop.detail)
        }
    }

    /// The end of a tape can only be noticed through an adapter TapeBridge reads itself.
    private var stopRule: Binding<StopRule> {
        let stop = capture.binding(\.stop)
        return capture.usesMacDevice && capture.settings.stop == .tapeEnds ? Binding(get: { .manual }, set: { stop.wrappedValue = $0 }) : stop
    }

    // MARK: Picture and sound

    private var picture: some View {
        SettingsSection(title: "Picture") {
            MenuRow("Shape", selection: capture.binding(\.widescreen)) {
                Text("Standard 4:3").tag(false)
                Text("Wide 16:9").tag(true)
            }
            Note("If people look tall and thin, choose Wide.")
            if capture.settings.changesPicture {
                edges
                Toggle("Reduce picture noise", isOn: Binding(get: { capture.settings.reducesPictureNoise }, set: { on in
                    capture.update { $0.reducesPictureNoise = on }
                    if on { viewing.isComparing = true } // it's easy to miss without the original beside it
                }))
                Note("Smooths the grain in still parts of the picture. The preview shows it live\(capture.settings.reducesPictureNoise ? ": drag the line to compare" : ", before and after").")
            } else { Note("The whole picture is saved, black edges included. To trim it, turn on “Include my…” above.") }
        }
    }

    @ViewBuilder private var edges: some View {
        MenuRow("Edges", selection: capture.binding(\.framing)) { ForEach(Framing.allCases, id: \.self) { Text($0.title).tag($0) } }
        Note(capture.settings.framing.detail)
        if capture.settings.framing == .manual { TrimControls(trim: capture.binding(\.trim), found: capture.blackEdges) }
        if let crop = capture.crop {
            HStack(alignment: .firstTextBaseline) {
                Note("Cuts \(crop.cutInWords(from: (PictureFrame.tapeWidth, capture.settings.frameHeight))).")
                Spacer()
                Button(viewing.showsCutEdges ? "Hide" : "Show") { viewing.showsCutEdges.toggle() }.accessibilityLabel(viewing.showsCutEdges ? "Hide cut edges" : "Show what is cut off")
            }
        } else if capture.settings.framing != .full { Note("Nothing is being cut off right now.") }
    }

    private var sound: some View {
        SettingsSection(title: "Sound") {
            let staysUntouched = capture.settings.goal == .archive && !capture.settings.includesChanges
            if staysUntouched { Note("The original keeps its sound untouched.\(capture.settings.makesMP4Copy ? " This is for the MP4." : "")") }
            if !staysUntouched || capture.settings.makesMP4Copy { SoundControls(sound: capture.binding(\.sound)) }
        }
    }

    private var look: some View {
        FoldedSection("Colours and sharpness", summary: capture.settings.look.isNeutral ? nil : "Changed", isOpen: $isChangingLook) {
            Note(!capture.settings.changesFile ? "Only changes the MP4. The original stays as it is on the tape."
                 : "Saved into the movie for good. You can also leave this alone and use Improve afterwards, which keeps both versions.")
            LookControls(look: capture.binding(\.look))
        }
    }

    private var pictureProblems: some View {
        FoldedSection("Fix a picture problem", isOpen: $isFixingPicture) { pictureFixes }
    }

    @ViewBuilder private var pictureFixes: some View {
        Note("Changing the cable or TV system restarts the preview for a moment.")
        MenuRow("Cable", selection: capture.binding(\.svideo)) {
            Text("AV cable (yellow RCA)").tag(false)
            Text("S-Video (round plug)").tag(true)
        }
        Note("The red and white RCA plugs carry the sound either way.")
        MenuRow("TV system", selection: capture.binding(\.tvSystem)) {
            Text("Automatic (\(capture.settings.pal ? "PAL" : "NTSC"))").tag(TVSystem.automatic)
            Text("NTSC (Americas, Japan)").tag(TVSystem.ntsc)
            Text("PAL (Europe, elsewhere)").tag(TVSystem.pal)
        }
        Note("If the picture rolls or has no colour, try the other one.")
        Text("Buttons or a counter in the picture").fontWeight(.medium).padding(.top, 6)
        Note("The camera draws those, so they can't be clicked here and they will be recorded. Turn them off with the camera's Display button or in its menu.")
        Text("Bands that freeze or break up").fontWeight(.medium).padding(.top, 6)
        Note("Usually dirty heads in the camera or VCR, not the adapter. Run a head cleaning cassette, then play that part again.")
    }
}

private extension FileType {
    var archiveTitle: String {
        switch self {
        case .mp4: return "MP4, plays anywhere"
        case .mov: return "MOV, for editing"
        case .mkv: return "MKV, lossless"
        }
    }
    var archiveDetail: String {
        switch self {
        case .mp4: return "The highest quality H.264. Looks like the tape, but it isn't an exact copy."
        case .mov: return "ProRes HQ, for QuickTime and video editors. Looks the same as the tape, at a large size."
        case .mkv: return "FFV1, an exact copy of what the tape sends. Huge, and needs an app like VLC to play."
        }
    }
}

private extension RecordingGoal {
    var symbol: String {
        switch self {
        case .watch: return "tv"
        case .share: return "paperplane"
        case .youtube: return "play.rectangle"
        case .edit: return "scissors"
        case .archive: return "archivebox"
        case .custom: return "slider.horizontal.3"
        }
    }
}

extension CaptureController {
    /// Connects a control to one setting. Changes are ignored while recording.
    func binding<Value>(_ setting: WritableKeyPath<RecordingSettings, Value>) -> Binding<Value> {
        Binding(get: { self.settings[keyPath: setting] }, set: { value in self.update { $0[keyPath: setting] = value } })
    }
}
