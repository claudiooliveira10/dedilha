import CryptoKit
import Foundation
import ImageIO
import PainelModel
import UniformTypeIdentifiers

public enum AssetError: LocalizedError, Equatable, Sendable {
    case notAnImage, tooLarge, damaged

    public var errorDescription: String? {
        switch self {
        case .notAnImage: String(localized: "This file is not an image that can be used.", bundle: .module)
        case .tooLarge: String(localized: "This image is too large. Choose a smaller one.", bundle: .module)
        case .damaged: String(localized: "The image received is damaged.", bundle: .module)
        }
    }
}

/// Imagens do utilizador, com o SHA-256 do conteúdo como nome, e ícones de apps recebidos do Mac.
public final class AssetStore: Sendable {
    /// Em base64 tem de caber numa mensagem de 1 MiB.
    static let maxStoredSize = 700_000
    private static let maxSide = 1_600
    private static let maxInputSize = 100_000_000
    private static let maxInputPixels = 200_000_000

    private let directory: URL
    /// `NSCache` é segura entre threads, mas não está marcada como `Sendable`.
    private nonisolated(unsafe) let cache = NSCache<NSString, NSData>()

    public init(directory: URL) {
        self.directory = directory
        cache.totalCostLimit = 30_000_000
    }

    /// Reduz e guarda uma imagem escolhida pelo utilizador; devolve o seu `assetID`.
    /// A imagem é codificada de novo, por isso perde os metadados (como o local da fotografia).
    public func store(imageData: Data) throws -> String {
        guard imageData.count <= Self.maxInputSize else { throw AssetError.tooLarge }
        guard let source = CGImageSourceCreateWithData(imageData as CFData, nil), let size = Self.pixelSize(source) else { throw AssetError.notAnImage }
        guard size.width <= Self.maxInputPixels / size.height else { throw AssetError.tooLarge }
        for side in [Self.maxSide, 1_200, 900, 600, 400, 256] {
            guard let data = Self.reduced(source, to: min(side, max(size.width, size.height))) else { throw AssetError.notAnImage }
            if data.count <= Self.maxStoredSize {
                let id = Self.hash(data)
                try write(data, for: .image(assetID: id))
                return id
            }
        }
        throw AssetError.tooLarge
    }

    public func data(for key: AssetKey) -> Data? {
        guard let name = Self.fileName(for: key) else { return nil }
        if let cached = cache.object(forKey: name as NSString) { return cached as Data }
        guard let data = try? Data(contentsOf: directory.appending(path: name)) else { return nil }
        cache.setObject(data as NSData, forKey: name as NSString, cost: data.count)
        return data
    }

    func containsImage(_ id: String) -> Bool {
        Self.isImageID(id) && FileManager.default.fileExists(atPath: directory.appending(path: id).path)
    }

    /// Guarda dados vindos do outro aparelho, depois de confirmar que são uma imagem pequena e, nas do utilizador, a que foi pedida.
    public func save(_ d: Data, for key: AssetKey) throws {
        guard Self.isValid(d, for: key) else { throw AssetError.damaged }
        try write(d, for: key)
    }

    static func isValid(_ data: Data, for key: AssetKey) -> Bool {
        guard data.count <= maxStoredSize else { return false }
        if case .image(let id) = key, id != hash(data) { return false }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let size = pixelSize(source) else { return false }
        return max(size.width, size.height) <= maxSide
    }

    static func isImageID(_ id: String) -> Bool {
        id.utf8.count == 64 && id.utf8.allSatisfy { (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) || (UInt8(ascii: "a")...UInt8(ascii: "f")).contains($0) }
    }

    /// Apaga as imagens do utilizador que já nada usa. Os ícones de apps ficam.
    func removeImages(except used: Set<String>) {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        for name in files where Self.isImageID(name) && !used.contains(name) {
            try? FileManager.default.removeItem(at: directory.appending(path: name))
            cache.removeObject(forKey: name as NSString)
        }
    }

    private func write(_ data: Data, for key: AssetKey) throws {
        guard let name = Self.fileName(for: key) else { throw AssetError.damaged }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: directory.appending(path: name), options: .atomic)
        cache.setObject(data as NSData, forKey: name as NSString, cost: data.count)
    }

    /// Nomes só com algarismos hexadecimais: um identificador recebido nunca chega a ser um caminho.
    private static func fileName(for key: AssetKey) -> String? {
        switch key {
        case .image(let id): isImageID(id) ? id : nil
        case .appIcon(let bundleID): "app-" + hash(Data(bundleID.utf8))
        }
    }

    private static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func pixelSize(_ source: CGImageSource) -> (width: Int, height: Int)? {
        guard CGImageSourceGetCount(source) > 0,
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int, let height = info[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0 else { return nil }
        return (width, height)
    }

    private static func reduced(_ source: CGImageSource, to side: Int) -> Data? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: side,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let isOpaque = [.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo)
        let data = NSMutableData(), type: UTType = isOpaque ? .jpeg : .png
        guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}
