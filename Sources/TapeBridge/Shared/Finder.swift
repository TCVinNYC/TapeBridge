import AppKit

enum Finder {
    static func open(_ folder: RecordingFolder) {
        try? folder.create()
        NSWorkspace.shared.open(folder.url)
    }
    static func show(_ files: [URL]) { NSWorkspace.shared.activateFileViewerSelecting(files) }
}
