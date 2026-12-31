import SwiftUI

/// Joins recording to the parts of the app it doesn't know about: improving a movie, and new versions.
struct MainWindow: View {
    let capture: CaptureController, editor: ClipEditor
    @ObservedObject var updates: UpdateChecker
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        RecordView(capture: capture, improve: improve) {
            if let release = updates.announced { UpdateBanner(version: release.version.description, page: release.page, close: updates.dismiss) }
        }
        .onOpenURL { if $0.isFileURL { improve($0) } } // Open With in the Finder, or a file dropped on the app's icon
    }

    private func improve(_ movie: URL) {
        editor.open(movie)
        openWindow(id: ImproveWindow.id)
    }
}

private struct UpdateBanner: View {
    let version: String, page: URL, close: () -> Void
    var body: some View {
        Card {
            HStack(spacing: 10) {
                Image(systemName: "arrow.down.circle.fill").foregroundStyle(Color.tape).accessibilityHidden(true)
                Text("TapeBridge \(version) is available").fontWeight(.semibold)
                Spacer()
                Link("See What's New", destination: page)
                CloseButton(action: close)
            }
        }
    }
}
