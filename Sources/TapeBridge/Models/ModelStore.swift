import CryptoKit
import Foundation
import TapeBridgeKit

/// The AI models on this Mac: downloads them when asked, checks them, and deletes them again.
/// Nothing is downloaded by itself, and nothing about the person or their tapes is sent. Runs on the main thread.
final class ModelStore: ObservableObject {
    enum State: Equatable { case absent, downloading(Double), ready, failed(String) }

    /// Something a person can choose, from the catalogue or from a file of their own.
    struct Model: Identifiable, Equatable {
        let id: String, name: String, detail: String
        /// Nil for a model someone added themselves.
        let listing: ModelListing?
        /// How many times wider and taller it makes a picture.
        let scale: Int
        fileprivate let files: [URL]
        var hasStrength: Bool { files.count == 2 }
    }

    @Published private(set) var states: [String: State] = [:]
    @Published private(set) var added: [Model] = []

    let folder: URL
    private let catalogue: [ModelListing]
    private var downloads: [String: Task<Void, Never>] = [:]
    /// What was found in the files people added, so each is only read once.
    private var scales: [URL: Int] = [:]

    /// Setting TAPEBRIDGE_MODELS to a folder keeps a test run away from someone's real models.
    init(folder: URL? = ProcessInfo.processInfo.environment["TAPEBRIDGE_MODELS"].map { URL(fileURLWithPath: $0, isDirectory: true) }, catalogue: [ModelListing] = ModelListing.all) {
        self.folder = folder ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("TapeBridge/Models", isDirectory: true)
        self.catalogue = catalogue
        refresh()
    }

    var models: [Model] {
        catalogue.map { Model(id: $0.id, name: $0.name, detail: $0.detail, listing: $0, scale: $0.scale, files: files(of: $0)) } + added
    }
    func state(of model: Model) -> State { model.listing == nil ? .ready : states[model.id] ?? .absent }
    func model(_ id: String) -> Model? { models.first { $0.id == id } }

    /// Looks at what is there. Someone may have moved files around in the Finder.
    func refresh() {
        for listing in catalogue where downloads[listing.id] == nil {
            let isThere = zip(files(of: listing), listing.files).allSatisfy { Self.size(of: $0) == $1.bytes }
            if isThere { states[listing.id] = .ready } else if states[listing.id] == .ready { states[listing.id] = .absent }
        }
        let files = (try? FileManager.default.contentsOfDirectory(at: addedFolder, includingPropertiesForKeys: nil)) ?? []
        added = files.filter { Self.fileTypes.contains($0.pathExtension.lowercased()) }.sorted { $0.lastPathComponent < $1.lastPathComponent }.compactMap { file in
            guard let scale = scales[file] ?? (try? Network(ModelWeights(contentsOf: file)))?.scale else { return nil }
            scales[file] = scale
            return Model(id: "added/\(file.lastPathComponent)", name: file.deletingPathExtension().lastPathComponent, detail: "Added by you. Makes pictures \(scale) times wider and taller.",
                         listing: nil, scale: scale, files: [file])
        }
    }

    // MARK: Downloading and deleting

    func download(_ listing: ModelListing) {
        guard downloads[listing.id] == nil, states[listing.id] != .ready else { return }
        states[listing.id] = .downloading(0)
        let targets = files(of: listing)
        downloads[listing.id] = Task { @MainActor [weak self] in
            var result = State.ready
            do {
                var done = 0
                for (file, target) in zip(listing.files, targets) {
                    let before = done
                    try await Self.fetch(file, to: target) { bytes in self?.arrived(before + bytes, of: listing) }
                    done += file.bytes
                }
            } catch {
                result = Task.isCancelled ? .absent : .failed((error as? DownloadProblem)?.errorDescription ?? "The download didn't finish. \(error.localizedDescription)")
                targets.forEach { try? FileManager.default.removeItem(at: $0) }
            }
            self?.downloads[listing.id] = nil
            self?.states[listing.id] = result
        }
    }

    private func arrived(_ bytes: Int, of listing: ModelListing) {
        DispatchQueue.main.async { if case .downloading? = self.states[listing.id] { self.states[listing.id] = .downloading(Double(bytes) / Double(listing.bytes)) } }
    }

    func cancelDownload(_ listing: ModelListing) { downloads[listing.id]?.cancel() }

    func delete(_ model: Model) {
        if let listing = model.listing { try? FileManager.default.removeItem(at: folder.appendingPathComponent(listing.id)) }
        else { model.files.forEach { try? FileManager.default.removeItem(at: $0) } }
        refresh()
    }

    /// How much room it takes on the disk.
    func bytes(of model: Model) -> Int { model.files.reduce(0) { $0 + (Self.size(of: $1) ?? 0) } }

    /// Copies in a file someone downloaded themselves, after making sure that it can be used.
    func add(_ file: URL) throws -> Model {
        _ = try Network(ModelWeights(contentsOf: file))
        try FileManager.default.createDirectory(at: addedFolder, withIntermediateDirectories: true)
        let target = addedFolder.appendingPathComponent(file.lastPathComponent)
        if target.standardizedFileURL != file.standardizedFileURL {
            guard !FileManager.default.fileExists(atPath: target.path) else { throw AddProblem.alreadyThere }
            try FileManager.default.copyItem(at: file, to: target)
        }
        refresh()
        guard let model = added.first(where: { $0.id == "added/\(target.lastPathComponent)" }) else { throw ModelFileError.notAModel }
        return model
    }

    // MARK: Using one

    /// Reads a model. `strength` mixes the two versions some models have: 1 cleans the most. Takes a moment, so not on the main thread.
    static func network(_ model: Model, strength: Double) throws -> Network {
        let networks = try model.files.map { try Network(ModelWeights(contentsOf: $0)) }
        return networks.count == 2 ? try networks[1].mixed(with: networks[0], share: strength) : networks[0]
    }

    // MARK: Files

    static let fileTypes = ["pth", "safetensors"]
    private var addedFolder: URL { folder.appendingPathComponent("Added", isDirectory: true) }
    private func files(of listing: ModelListing) -> [URL] { listing.files.map { folder.appendingPathComponent(listing.id, isDirectory: true).appendingPathComponent($0.name) } }
    private static func size(of file: URL) -> Int? { (try? FileManager.default.attributesOfItem(atPath: file.path))?[.size] as? Int }

    enum AddProblem: LocalizedError {
        case alreadyThere
        var errorDescription: String? { "A model with this name has already been added." }
    }
    enum DownloadProblem: LocalizedError {
        case unavailable, changed
        var errorDescription: String? {
            self == .unavailable ? "The model isn't available right now. Try again later." : "The downloaded file isn't the one that was tested with TapeBridge, so it was deleted."
        }
    }

    /// Downloads to a temporary place, and only keeps exactly the file that was tested.
    private static func fetch(_ file: ModelListing.File, to target: URL, progress: @escaping (Int) -> Void) async throws {
        let watcher = DownloadWatcher(progress)
        var request = URLRequest(url: file.address, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpShouldHandleCookies = false
        let (temporary, response) = try await URLSession(configuration: .ephemeral).download(for: request, delegate: watcher)
        defer { try? FileManager.default.removeItem(at: temporary) }
        if let response = response as? HTTPURLResponse, response.statusCode != 200 { throw DownloadProblem.unavailable }
        guard size(of: temporary) == file.bytes, SHA256.hash(data: try Data(contentsOf: temporary)).map({ String(format: "%02x", $0) }).joined() == file.sha256 else { throw DownloadProblem.changed }
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: target)
        try FileManager.default.moveItem(at: temporary, to: target)
    }

    private final class DownloadWatcher: NSObject, URLSessionTaskDelegate {
        private let progress: (Int) -> Void
        private var observation: NSKeyValueObservation?
        init(_ progress: @escaping (Int) -> Void) { self.progress = progress }
        func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
            observation = task.observe(\.countOfBytesReceived) { [progress] task, _ in progress(Int(task.countOfBytesReceived)) }
        }
    }
}
