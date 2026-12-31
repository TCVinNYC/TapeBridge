import Foundation

/// A free model that can be downloaded in the app. docs/models.md explains how these were chosen and how to add one.
public struct ModelListing: Identifiable, Equatable {
    public struct File: Equatable {
        public let address: URL, bytes: Int, sha256: String
        public var name: String { address.lastPathComponent }

        public init(address: URL, bytes: Int, sha256: String) {
            self.address = address
            self.bytes = bytes
            self.sha256 = sha256
        }
    }

    public let id: String, name: String, detail: String
    public let author: String, licence: String, licencePage: URL, page: URL
    /// One file, or two versions of the same network. With two, the first cleans strongly and the second keeps more grain, and they can be mixed.
    public let files: [File]
    /// How many times wider and taller it makes a picture.
    public let scale: Int

    public init(id: String, name: String, detail: String, author: String, licence: String, licencePage: URL, page: URL, files: [File], scale: Int) {
        self.id = id
        self.name = name
        self.detail = detail
        self.author = author
        self.licence = licence
        self.licencePage = licencePage
        self.page = page
        self.files = files
        self.scale = scale
    }

    public var bytes: Int { files.reduce(0) { $0 + $1.bytes } }
    public var hasStrength: Bool { files.count == 2 }

    private static let realESRGAN = "https://github.com/xinntao/Real-ESRGAN/releases/download/v0.2.5.0/"

    public static let all = [
        ModelListing(
            id: "real-esrgan-general-v3", name: "Real-ESRGAN", detail: "Clean and sharp. The best choice for most tapes. At full strength, faces can look a little painted.",
            author: "Xintao Wang and others", licence: "BSD 3-Clause", licencePage: URL(string: "https://github.com/xinntao/Real-ESRGAN/blob/master/LICENSE")!,
            page: URL(string: "https://github.com/xinntao/Real-ESRGAN")!,
            files: [File(address: URL(string: realESRGAN + "realesr-general-x4v3.pth")!, bytes: 4_885_111, sha256: "8dc7edb9ac80ccdc30c3a5dca6616509367f05fbc184ad95b731f05bece96292"),
                    File(address: URL(string: realESRGAN + "realesr-general-wdn-x4v3.pth")!, bytes: 4_885_111, sha256: "1641f8c4464b9f097c9fdda5589273713f67cf59f3d909e0bd688f0cee269dca")], scale: 4),
        ModelListing(
            id: "vhs2hd", name: "VHS2HD", detail: "Made for VHS. More natural than Real-ESRGAN but many times slower, so it suits short clips.",
            author: "asterixcool", licence: "CC BY-SA 4.0", licencePage: URL(string: "https://creativecommons.org/licenses/by-sa/4.0/")!,
            page: URL(string: "https://github.com/starinspace/StarinspaceUpscale")!,
            files: [File(address: URL(string: "https://github.com/starinspace/StarinspaceUpscale/releases/download/Models/2xVHS2HD-RealPLKSR.pth")!, bytes: 29_580_290,
                         sha256: "a702c79ec1d0421b46e91b1848b384a064b88ecffd14cffc998ded716a9e2d8a")], scale: 2),
    ]
}
