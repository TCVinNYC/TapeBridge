import AVFoundation
import SwiftUI

/// The live picture of a device that works through macOS.
struct MacVideoPreview: NSViewRepresentable {
    let session: AVCaptureSession

    final class LayerView: NSView {
        let video: AVCaptureVideoPreviewLayer
        init(_ session: AVCaptureSession) {
            video = AVCaptureVideoPreviewLayer(session: session)
            video.videoGravity = .resizeAspect
            super.init(frame: .zero)
            layer = video
            wantsLayer = true
        }
        required init?(coder: NSCoder) { nil }
    }

    func makeNSView(context: Context) -> LayerView { LayerView(session) }
    func updateNSView(_ view: LayerView, context: Context) { if view.video.session !== session { view.video.session = session } }
}
