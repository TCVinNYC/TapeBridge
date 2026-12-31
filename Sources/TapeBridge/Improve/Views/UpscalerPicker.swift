import SwiftUI
import TapeBridgeKit
import UniformTypeIdentifiers

/// Every way to make the picture larger or sharper, including models that aren't on this Mac yet.
struct UpscalerPicker: View {
    @ObservedObject var editor: ClipEditor
    @ObservedObject var models: ModelStore
    @State private var problem: String?
    /// Chosen as soon as it has arrived.
    @State private var wanted: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            row(.none, "Keep its size", "No enlarging, and no AI.")
            row(.plain, "Enlarge without AI", "Quick and faithful, but adds no detail.")
            row(.apple, "Apple", "Built into macOS. Removes noise, then doubles the size. Fast, with careful results.")
            ForEach(models.models) { model in modelRow(model) }
            Button("Add a Model File…", action: addModel).padding(.top, 4).help("For .pth or .safetensors files of the Compact or RealPLKSR kind")
            if let problem { Label(problem, systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
        }
    }

    private func row(_ upscaler: Upscaler, _ name: String, _ detail: String) -> some View {
        choice(upscaler, name, detail, isReady: true) { EmptyView() }
    }

    private func modelRow(_ model: ModelStore.Model) -> some View {
        let state = models.state(of: model)
        return choice(.model(model.id), model.name, model.detail, isReady: state == .ready) {
            switch state {
            case .absent: download(model)
            case .downloading(let share):
                ProgressView(value: share).frame(width: 60).accessibilityLabel("Downloading \(model.name)")
                Button("Cancel") { if let listing = model.listing { models.cancelDownload(listing) } }
            case .failed(let reason):
                download(model).help(reason)
            case .ready: EmptyView()
            }
            ModelMenu(model: model, isReady: state == .ready, bytes: models.bytes(of: model)) {
                if editor.upscaler == .model(model.id) { editor.choose(.none) }
                models.delete(model)
            }
        }
        .onChange(of: state) { new in
            guard wanted == model.id else { return }
            if case .failed(let reason) = new { problem = reason }
            if new == .ready { editor.choose(.model(model.id)) }
            if case .downloading = new {} else { wanted = nil }
        }
    }

    private func download(_ model: ModelStore.Model) -> some View {
        Button("Get \(exactSize(Double(model.listing?.bytes ?? 0)))") {
            problem = nil
            wanted = model.id
            if let listing = model.listing { models.download(listing) }
        }
        .accessibilityLabel("Download \(model.name)")
    }

    private func choice<Extras: View>(_ upscaler: Upscaler, _ name: String, _ detail: String, isReady: Bool, @ViewBuilder extras: () -> Extras) -> some View {
        let isChosen = editor.upscaler == upscaler, obstacle = editor.obstacle(to: upscaler), canChoose = isReady && obstacle == nil
        return Button { editor.choose(upscaler) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Image(systemName: isChosen ? "largecircle.fill.circle" : "circle").foregroundStyle(isChosen ? Color.tape : .secondary).opacity(canChoose ? 1 : 0.35)
                VStack(alignment: .leading, spacing: 4) {
                    Text(name).fontWeight(.semibold)
                    Note(obstacle ?? detail)
                }
                Spacer(minLength: 0)
            }
            .padding(9).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(!canChoose).accessibilityLabel("\(name). \(obstacle ?? detail)").accessibilityAddTraits(isChosen ? .isSelected : [])
        .overlay(alignment: .topTrailing) { HStack(spacing: 8, content: extras).padding(7) }
        .background(isChosen ? Color.tape.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 9))
    }

    private func addModel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ModelStore.fileTypes.compactMap { UTType(filenameExtension: $0) }
        panel.message = "Choose a model you downloaded yourself. Compact and RealPLKSR upscalers work; openmodeldb.info lists many free ones."
        panel.prompt = "Add"
        guard panel.runModal() == .OK, let file = panel.url else { return }
        do {
            let model = try models.add(file)
            problem = nil
            editor.choose(.model(model.id))
        } catch { problem = error.localizedDescription }
    }
}

/// Who made a model, on what terms, and how to get rid of it.
private struct ModelMenu: View {
    let model: ModelStore.Model, isReady: Bool, bytes: Int
    let delete: () -> Void

    var body: some View {
        Menu {
            if let listing = model.listing {
                Section("By \(listing.author)") {
                    Link("About This Model", destination: listing.page)
                    Link("Licence: \(listing.licence)", destination: listing.licencePage)
                }
            }
            if isReady { Button("Delete from This Mac (\(exactSize(Double(bytes))))", role: .destructive, action: delete) }
        } label: { Image(systemName: "ellipsis.circle") }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("More about \(model.name)")
    }
}
