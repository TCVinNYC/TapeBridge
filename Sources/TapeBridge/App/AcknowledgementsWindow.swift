import SwiftUI
import TapeBridgeKit

/// The work of others that TapeBridge is built on, and its terms.
struct AcknowledgementsWindow: View {
    static let id = "acknowledgements"

    private struct Part: Identifiable {
        let name: String, use: String, licence: String, page: String
        var id: String { name }
    }
    private static let included = [
        Part(name: "FFmpeg", use: "Reads and writes every movie. A separate program inside the app.", licence: "GPL 2 or later", page: "https://ffmpeg.org"),
        Part(name: "x264", use: "Makes H.264 video. Part of the FFmpeg program.", licence: "GPL 2 or later", page: "https://www.videolan.org/developers/x264.html"),
        Part(name: "libusb", use: "Talks to the adapter.", licence: "LGPL 2.1 or later", page: "https://libusb.info"),
        Part(name: "Linux USBTV driver", use: "The adapter's settings, by Lubomir Rintel and Federico Simoncelli.", licence: "BSD style",
             page: "https://github.com/torvalds/linux/tree/master/drivers/media/usb/usbtv"),
    ]
    private static let optional = ModelListing.all.map { Part(name: $0.name, use: "By \($0.author).", licence: $0.licence, page: $0.page.absoluteString) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("TapeBridge is free and open source, under the MIT licence.")
            section("Included in the app", Self.included)
            section("AI models you can download", Self.optional)
            HStack {
                Button("Read the Licences") { open("Licenses") }
                Button("Read All Notices") { open("THIRD_PARTY_NOTICES.md") }
            }
            .padding(.top, 4)
        }
        .padding(20).frame(width: 520, alignment: .leading)
    }

    private func section(_ title: String, _ parts: [Part]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline).padding(.top, 4)
            ForEach(parts) { part in
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 1) {
                        if let page = URL(string: part.page) { Link(part.name, destination: page) }
                        Note(part.use)
                    }
                    Spacer()
                    Text(part.licence).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func open(_ file: String) {
        if let resource = Bundle.main.resourceURL?.appendingPathComponent(file) { NSWorkspace.shared.open(resource) }
    }
}
