import AVFoundation
import SwiftUI
import TapeBridgeKit

/// Shows where the video comes from, and opens the list of everything connected.
struct SourceCard: View {
    @ObservedObject var capture: CaptureController
    @State private var isOpen = false

    var body: some View {
        SettingsSection(title: "Video from") {
            Button { isOpen = true } label: {
                HStack(spacing: 12) {
                    Image(systemName: symbol).font(.title2).foregroundStyle(Color.tape).frame(width: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(capture.source?.name ?? "Nothing connected yet").font(.title3.weight(.semibold)).lineLimit(1)
                        Text(status).font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down").foregroundStyle(.secondary)
                }
                .padding(12).contentShape(Rectangle())
                .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows everything connected to this Mac")
            .popover(isPresented: $isOpen, arrowEdge: .leading) { SourceList(capture: capture) { isOpen = false } }
            // The guide over the picture already explains this when there is no source.
            if let device = capture.devices.newest, capture.source != nil, capture.devices.unusable.contains(device) { UnusableDevice(device: device) }
        }
    }

    private var symbol: String {
        switch capture.source {
        case .macDevice: return "web.camera"
        case .simulated: return "testtube.2"
        default: return "cable.connector"
        }
    }
    private var status: String {
        switch capture.phase {
        case .waiting: return "See what's plugged in"
        case .connecting: return "Connecting…"
        case .paused: return "Paused"
        default: return capture.findings.isBlank && !capture.isBusy ? "Connected, no tape playing" : "Connected"
        }
    }
}

private struct SourceList: View {
    @ObservedObject var capture: CaptureController
    let close: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                SettingsSection(title: "Record from") {
                    VStack(spacing: 2) {
                        row("Automatic", "Finds and opens your adapter by itself", "wand.and.stars", .automatic)
                        ForEach(capture.devices.adapters) { row($0.name, capture.source == .adapter($0) ? "In use now" : $0.advice, "cable.connector", .adapter(key: $0.key)) }
                        ForEach(capture.devices.cameras, id: \.uniqueID) { camera in
                            row(camera.localizedName, MacVideoSource.isCaptureStick(camera) ? "Capture adapter" : "Camera", "web.camera", .macDevice(id: camera.uniqueID))
                        }
                        if capture.choice == .simulated { row("Simulated tape", "For trying the app without a camera", "testtube.2", .simulated) }
                    }
                }
                ForEach(capture.devices.unusable) { UnusableDevice(device: $0) }
                SettingsSection(title: "Also plugged in") {
                    if capture.devices.unrelated.isEmpty { Note("No other USB devices.") }
                    ForEach(capture.devices.unrelated) { device in
                        HStack(alignment: .firstTextBaseline) {
                            Text(device.name)
                            Spacer()
                            Text(device.advice).foregroundStyle(.secondary)
                        }
                        .font(.callout)
                    }
                    Note("If your camera isn't in this list, the Mac can't see it. Turn it on, plug it straight into the Mac, and try a cable that carries data, not only power.")
                        .padding(.top, 4)
                }
            }
            .padding(18)
        }
        .frame(width: 460).frame(maxHeight: 620).tint(.tape)
    }

    private func row(_ title: String, _ detail: String, _ symbol: String, _ choice: SourceChoice) -> some View {
        let isChosen = capture.choice == choice
        return Button {
            capture.choose(choice)
            close()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.title3).frame(width: 28).foregroundStyle(Color.tape)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).fontWeight(.medium)
                    Text(detail).font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                if isChosen { Image(systemName: "checkmark").foregroundStyle(Color.tape) }
            }
            .padding(10).contentShape(Rectangle())
            .background(isChosen ? Color.tape.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain).accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

struct CopyClipsButton: View {
    var body: some View {
        Button("Copy Clips with Image Capture") {
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/System/Applications/Image Capture.app"), configuration: .init())
        }
    }
}
