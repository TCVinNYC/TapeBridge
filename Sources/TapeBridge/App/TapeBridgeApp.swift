import AppKit
import SwiftUI

@main struct TapeBridgeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("TapeBridge", id: "main") { MainWindow(capture: delegate.capture, editor: delegate.editor, updates: delegate.updates) }
            .defaultSize(width: 1180, height: 800)
            .commands {
                RecordingCommands(menus: delegate.menus, capture: delegate.capture)
                AppCommands(appearance: delegate.appearance, updates: delegate.updates)
            }
        Window("Improve a Video", id: ImproveWindow.id) { ImproveWindow(editor: delegate.editor) }
            .defaultSize(width: 1180, height: 800)
            .closedAtLaunch()
        Window("Acknowledgements", id: AcknowledgementsWindow.id) { AcknowledgementsWindow() }
            .windowResizability(.contentSize)
            .closedAtLaunch()
        Settings { SettingsWindow(appearance: delegate.appearance, updates: delegate.updates) }
    }
}

private extension Scene {
    /// Before macOS 15, a window left open when quitting may come back empty. That's harmless.
    func closedAtLaunch() -> some Scene {
        if #available(macOS 15, *) { return restorationBehavior(.disabled) } else { return self }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let capture = CaptureController()
    private(set) lazy var editor = ClipEditor()
    private(set) lazy var menus = MenuState(capture)
    let appearance = AppearanceSetting(), updates = UpdateChecker()

    func applicationWillFinishLaunching(_ notification: Notification) { appearance.apply() }
    func applicationDidBecomeActive(_ notification: Notification) { updates.checkIfDue() }
    func applicationDidFinishLaunching(_ notification: Notification) {
        capture.readyToQuit = { NSApp.reply(toApplicationShouldTerminate: true) }
        capture.begin()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if editor.isSaving {
            let question = NSAlert()
            question.messageText = "A movie is still being improved"
            question.informativeText = "If you quit now, the new version is thrown away. The original isn't affected."
            question.addButton(withTitle: "Keep Working")
            question.addButton(withTitle: "Quit Anyway")
            guard question.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
            editor.cancelSaving()
        }
        return capture.prepareToQuit() ? .terminateNow : .terminateLater
    }
}
