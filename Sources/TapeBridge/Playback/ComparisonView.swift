import SwiftUI

/// A picture before its changes, after them, or both with a line that can be dragged across.
struct ComparisonView: View {
    enum Mode { case before, split, after }

    let picture: ComparisonPicture, mode: Mode
    @State private var divider = 0.5
    private var isComparing: Bool { mode == .split }

    var body: some View {
        GeometryReader { area in
            ZStack(alignment: .leading) {
                Screen(picture: picture, divider: mode == .before ? 1 : mode == .after ? 0 : divider)
                if isComparing {
                    labels
                    line(width: area.size.width)
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { move(to: $0.location.x / area.size.width) }, including: isComparing ? .all : .none)
        }
    }

    private func move(to place: Double) { divider = min(1, max(0, place)) }

    private func line(width: Double) -> some View {
        ZStack {
            Rectangle().fill(.white).frame(width: 2).shadow(color: .black.opacity(0.6), radius: 2)
            Image(systemName: "arrow.left.and.right").font(.body.weight(.semibold)).foregroundStyle(.black)
                .frame(width: 36, height: 36).background(.white, in: Circle()).shadow(color: .black.opacity(0.5), radius: 4)
        }
        .frame(width: 44).contentShape(Rectangle())
        .onHover { $0 ? NSCursor.resizeLeftRight.push() : NSCursor.pop() }
        .offset(x: divider * width - 22)
        .accessibilityElement()
        .accessibilityLabel("Dividing line between before and after")
        .accessibilityValue("\(Int(divider * 100)) percent before")
        .accessibilityAdjustableAction { direction in move(to: divider + (direction == .increment ? 0.1 : -0.1)) }
    }

    private var labels: some View {
        VStack {
            Spacer()
            HStack {
                Pill { Text("Before") }.opacity(divider > 0.15 ? 1 : 0)
                Spacer()
                Pill { Text("After") }.opacity(divider < 0.85 ? 1 : 0)
            }
        }
        .padding(12).allowsHitTesting(false).accessibilityHidden(true)
    }

    private struct Screen: NSViewRepresentable {
        let picture: ComparisonPicture, divider: Double
        func makeNSView(context: Context) -> ScreenView { ScreenView(picture) }
        func updateNSView(_ view: ScreenView, context: Context) { view.divider = divider }
    }
}
