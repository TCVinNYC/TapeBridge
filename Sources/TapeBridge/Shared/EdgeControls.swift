import SwiftUI
import TapeBridgeKit

/// How much to cut from each side, while the preview shows the result.
struct TrimControls: View {
    @Binding var trim: EdgeTrim
    let found: EdgeTrim?
    var pictureWidth = PictureFrame.tapeWidth

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 6) {
                GridRow { side("Top", \.top, limit.vertical); side("Bottom", \.bottom, limit.vertical) }
                GridRow { side("Left", \.left, limit.horizontal); side("Right", \.right, limit.horizontal) }
            }
            HStack {
                Button("Use What Was Found") { if let found { trim = found } }.disabled(found == nil || found == trim)
                Button("Reset") { trim = EdgeTrim() }.disabled(trim == EdgeTrim())
            }
        }
    }

    private var limit: (horizontal: Int, vertical: Int) { EdgeTrim.limit(width: pictureWidth) }
    private func side(_ name: String, _ side: WritableKeyPath<EdgeTrim, Int>, _ limit: Int) -> some View {
        Stepper(value: Binding(get: { trim[keyPath: side] }, set: { trim[keyPath: side] = $0 }), in: 0...limit, step: 2) {
            HStack { Text(name); Spacer(); Text("\(trim[keyPath: side])").monospacedDigit().foregroundStyle(.secondary) }.frame(width: 92)
        }
    }
}

/// Marks what is cut off around the part that is kept. Coloured rather than darkened, because edges are usually black already.
struct CutEdges: View {
    let crop: CropRect, size: (width: Int, height: Int)

    var body: some View {
        GeometryReader { area in
            let across = area.size.width / Double(size.width), down = area.size.height / Double(size.height)
            let kept = CGRect(x: Double(crop.x) * across, y: Double(crop.y) * down, width: Double(crop.width) * across, height: Double(crop.height) * down)
            Path { path in
                path.addRect(CGRect(origin: .zero, size: area.size))
                path.addRect(kept)
            }
            .fill(Color.orange.opacity(0.5), style: FillStyle(eoFill: true))
            Path(kept).stroke(.white, style: StrokeStyle(lineWidth: 1.5, dash: [7, 5]))
        }
        .allowsHitTesting(false).accessibilityElement().accessibilityLabel("Cut off: \(crop.cutInWords(from: size))")
    }
}
