import SwiftUI

extension Color {
    /// The icon's teal, darkened in light mode so it stays readable.
    static let tape = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0.45, green: 0.90, blue: 0.75, alpha: 1)
            : NSColor(srgbRed: 0.05, green: 0.46, blue: 0.42, alpha: 1)
    })
}

/// Explains the control above it.
struct Note: View {
    let text: String
    var body: some View {
        Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
    init(_ text: String) { self.text = text }
}

/// A labelled menu. Labels share one width, so menus line up down the sidebar.
struct MenuRow<Value: Hashable, Options: View>: View {
    let title: String
    @Binding var selection: Value
    @ViewBuilder let options: Options

    init(_ title: String, selection: Binding<Value>, @ViewBuilder options: () -> Options) {
        self.title = title
        _selection = selection
        self.options = options()
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(title).frame(width: 78, alignment: .leading).accessibilityHidden(true)
            Picker(title, selection: $selection) { options }.labelsHidden().frame(maxWidth: .infinity)
        }
    }
}

struct SettingsSection<Content: View>: View {
    let title: String
    var trailing: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                if let trailing { Text(trailing).font(.callout).foregroundStyle(.secondary).padding(.trailing, 9) }
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A section that stays closed until it's wanted.
struct FoldedSection<Content: View>: View {
    let title: String, summary: String?
    @Binding var isOpen: Bool
    @ViewBuilder let content: Content

    init(_ title: String, summary: String? = nil, isOpen: Binding<Bool>, @ViewBuilder content: () -> Content) {
        self.title = title
        self.summary = summary
        _isOpen = isOpen
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Button { isOpen.toggle() } label: {
                HStack {
                    Text(title).font(.headline)
                    Spacer()
                    if let summary { Text(summary).font(.callout).foregroundStyle(.secondary) }
                    Image(systemName: isOpen ? "chevron.up" : "chevron.down").foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityValue(isOpen ? "Open" : "Closed")
            if isOpen { content }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// White text on a dark plate, readable over any picture.
struct Pill<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        content.font(.callout.weight(.medium)).monospacedDigit().foregroundStyle(.white)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 9))
    }
}

struct Card<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        content.padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
    }
}

struct CloseButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) { Image(systemName: "xmark").padding(4).contentShape(Rectangle()) }
            .buttonStyle(.borderless).accessibilityLabel("Dismiss")
    }
}

/// A slider from `-limit` to `limit` that shows its value and goes back to the middle.
struct ValueSlider: View {
    let name: String
    @Binding var value: Int
    let limit: Int, step: Int
    let text: (Int) -> String

    init(_ name: String, value: Binding<Int>, limit: Int, step: Int = 1, text: @escaping (Int) -> String) {
        self.name = name
        _value = value
        self.limit = limit
        self.step = step
        self.text = text
    }

    var body: some View {
        HStack(spacing: 8) {
            Slider(value: Binding(get: { Double(value) / Double(step) }, set: { value = Int($0.rounded()) * step }), in: -Double(limit / step)...Double(limit / step))
                .accessibilityLabel(name).accessibilityValue(text(value))
            Text(text(value)).monospacedDigit().frame(width: 72, alignment: .trailing)
            Button("Reset") { value = 0 }.disabled(value == 0)
        }
    }
}
