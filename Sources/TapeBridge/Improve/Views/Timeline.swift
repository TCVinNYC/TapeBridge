import SwiftUI
import TapeBridgeKit

/// The whole clip as a strip of pictures. Click to go somewhere, and drag either end to leave parts out.
struct Timeline: View {
    @ObservedObject var editor: ClipEditor
    @ObservedObject var clock: PlaybackClock
    let info: ClipInfo

    private static let height = 54.0, handle = 12.0

    var body: some View {
        GeometryReader { area in
            let width = area.size.width - Self.handle * 2
            ZStack(alignment: .topLeading) {
                strip(width: width).offset(x: Self.handle)
                    .gesture(DragGesture(minimumDistance: 0).onChanged { editor.player.seek(to: seconds($0.location.x - Self.handle, width)) })
                shade(from: 0, to: editor.edit.start(), width)
                shade(from: editor.edit.end(of: info), to: info.seconds, width)
                if let trial = editor.player.trial { outline(from: trial.from, to: trial.to, width, colour: .orange) }
                else {
                    outline(from: editor.edit.start(), to: editor.edit.end(of: info), width, colour: .tape)
                    handle("Start", at: editor.edit.start(), width, isStart: true)
                    handle("End", at: editor.edit.end(of: info), width, isStart: false)
                }
                playhead(width)
            }
            .coordinateSpace(name: "timeline")
        }
        .frame(height: Self.height)
    }

    private func place(_ seconds: Double, _ width: Double) -> Double { Self.handle + width * min(1, max(0, seconds / info.seconds)) }
    private func seconds(_ place: Double, _ width: Double) -> Double { min(1, max(0, place / max(1, width))) * info.seconds }

    private func strip(width: Double) -> some View {
        HStack(spacing: 0) {
            if editor.filmstrip.isEmpty { Rectangle().fill(.quaternary) }
            ForEach(Array(editor.filmstrip.enumerated()), id: \.offset) { _, picture in
                Image(decorative: picture, scale: 1).resizable().scaledToFill().frame(width: width / Double(editor.filmstrip.count), height: Self.height).clipped()
            }
        }
        .frame(width: max(0, width), height: Self.height).contentShape(Rectangle())
        .accessibilityElement().accessibilityLabel("Position in the clip").accessibilityValue(clockTime(clock.position))
        .accessibilityAdjustableAction { editor.player.seek(to: clock.position + ($0 == .increment ? 1 : -1) * max(1, info.seconds / 50)) }
    }

    private func shade(from: Double, to: Double, _ width: Double) -> some View {
        Rectangle().fill(.black.opacity(0.65)).frame(width: max(0, place(to, width) - place(from, width)), height: Self.height)
            .offset(x: place(from, width)).allowsHitTesting(false)
    }
    private func outline(from: Double, to: Double, _ width: Double, colour: Color) -> some View {
        Rectangle().strokeBorder(colour, lineWidth: 2).frame(width: max(0, place(to, width) - place(from, width)), height: Self.height)
            .offset(x: place(from, width)).allowsHitTesting(false)
    }

    private func playhead(_ width: Double) -> some View {
        Capsule().fill(.white).frame(width: 3, height: Self.height + 8).shadow(color: .black.opacity(0.7), radius: 1.5)
            .offset(x: place(clock.position, width) - 1.5, y: -4).allowsHitTesting(false)
    }

    private func handle(_ name: String, at moment: Double, _ width: Double, isStart: Bool) -> some View {
        RoundedRectangle(cornerRadius: 4).fill(Color.tape)
            .overlay { Capsule().fill(.white.opacity(0.85)).frame(width: 2, height: 18) }
            .frame(width: Self.handle, height: Self.height).contentShape(Rectangle().inset(by: -4))
            .offset(x: place(moment, width) - (isStart ? Self.handle : 0))
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("timeline")).onChanged { move(isStart, to: seconds($0.location.x - Self.handle, width)) })
            .help(isStart ? "Drag to leave out the beginning" : "Drag to leave out the end")
            .accessibilityElement().accessibilityLabel("\(name) of the new movie").accessibilityValue(clockTime(moment))
            .accessibilityAdjustableAction { move(isStart, to: moment + ($0 == .increment ? 1 : -1)) }
    }

    /// Shows the picture at the new start or end while it moves.
    private func move(_ isStart: Bool, to moment: Double) {
        editor.player.pause()
        if isStart { editor.setStart(moment) } else { editor.setEnd(moment) }
        editor.player.seek(to: isStart ? editor.edit.start() : editor.edit.end(of: info))
    }
}
