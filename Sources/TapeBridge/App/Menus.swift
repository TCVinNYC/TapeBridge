import Combine
import SwiftUI

/// What the menus depend on, and nothing else. Every change rebuilds them, even one that is open, so they must not
/// follow the time and size of a recording, which change several times a second.
final class MenuState: ObservableObject {
    struct Items: Equatable {
        var isBusy = false, isRecording = false, canRecord = false
        var isPaused = false, canPause = false
        var isSimulated = false
    }

    @Published private(set) var items = Items()
    private var watching: AnyCancellable?

    init(_ capture: CaptureController) {
        items = Items(capture)
        // It announces changes before making them, so look right after.
        watching = capture.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self, weak capture] in
            guard let self, let capture else { return }
            let new = Items(capture)
            if new != self.items { self.items = new }
        }
    }
}

private extension MenuState.Items {
    init(_ capture: CaptureController) {
        self.init(isBusy: capture.isBusy, isRecording: capture.phase == .recording, canRecord: capture.canRecord,
                  isPaused: capture.phase == .paused, canPause: !capture.isBusy && capture.phase != .waiting, isSimulated: capture.choice == .simulated)
    }
}

struct RecordingCommands: Commands {
    @ObservedObject var menus: MenuState
    /// Only for what the commands do. What they show comes from `menus`.
    let capture: CaptureController
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        let items = menus.items
        CommandGroup(replacing: .newItem) {
            Button(items.isBusy ? "Stop Recording" : "Record") { items.isBusy ? capture.stopRecording() : capture.startRecording() }
                .keyboardShortcut("r").disabled(!(items.canRecord || items.isRecording))
            Button(items.isPaused ? "Resume Preview" : "Pause Preview", action: capture.togglePause)
                .keyboardShortcut("p").disabled(!items.canPause)
            Button("Reconnect", action: capture.reconnect)
                .keyboardShortcut("r", modifiers: [.command, .shift]).disabled(items.isBusy)
            Divider()
            Button("Improve a Video…") { openWindow(id: ImproveWindow.id) }.keyboardShortcut("i")
            Button("Show Recordings in Finder") { Finder.open(capture.folder) }
            Divider()
            Toggle("Use a Simulated Tape", isOn: Binding(get: { items.isSimulated }, set: { capture.choose($0 ? .simulated : .automatic) }))
                .disabled(items.isBusy)
        }
        CommandGroup(replacing: .help) {
            Button("Acknowledgements") { openWindow(id: AcknowledgementsWindow.id) }
            Button("Copy Technical Log") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(capture.log.joined(separator: "\n"), forType: .string)
            }
        }
    }
}

struct AppCommands: Commands {
    @ObservedObject var appearance: AppearanceSetting
    let updates: UpdateChecker

    var body: some Commands {
        CommandGroup(after: .appInfo) { if updates.isPossible { Button("Check for Updates…", action: updates.checkAndTell) } }
        CommandGroup(before: .toolbar) {
            Picker("Appearance", selection: $appearance.choice) { ForEach(Appearance.allCases, id: \.self) { Text($0.title).tag($0) } }
        }
    }
}
