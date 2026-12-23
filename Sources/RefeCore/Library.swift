import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

public struct Reference: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let fileName: String
    public let added: Date
    public let width: Int
    public let height: Int
    public var title: String
    public var tags: [String] = []
    public var notes = ""
    public var source = ""
    public var favorite = false
    public var trashed = false
    public var revision = UUID()

    public func matches(_ query: String) -> Bool {
        let text = ([title, notes, source] + tags).joined(separator: " ")
        return query.split(whereSeparator: { $0.isWhitespace }).allSatisfy {
            text.localizedStandardContains(String($0))
        }
    }

    public static func tags(from text: String) -> [String] {
        var seen = Set<String>()
        return text.split(separator: ",").compactMap {
            let tag = $0.trimmingCharacters(in: .whitespacesAndNewlines)
            return !tag.isEmpty && seen.insert(tag.lowercased()).inserted ? tag : nil
        }
    }
}

public enum LibraryError: LocalizedError {
    case invalidFolder, invalidImage, changed, missing, invalidRecord, duplicateInTrash
    public var errorDescription: String? {
        switch self {
        case .invalidFolder: return "Elegí una biblioteca de Refe o una carpeta vacía."
        case .invalidImage: return "No se pudo leer esta imagen."
        case .changed: return "La referencia cambió en otra ventana o dispositivo. Volvé a abrirla antes de editar."
        case .missing: return "La biblioteca no está disponible. Verificá la ubicación en Finder."
        case .invalidRecord: return "El archivo de metadatos no es válido."
        case .duplicateInTrash: return "La imagen ya está en la papelera. Podés restaurarla desde ahí."
        }
    }
}

public struct Snapshot: Sendable {
    public var items: [Reference] = []
    public var pending = 0
    public var unreadable = 0
}

/// Metadata is authoritative. Each Mac can rebuild its entire index from the folder.
public actor Library {
    public nonisolated let root: URL
    private var images: URL { root.appendingPathComponent("Images", isDirectory: true) }
    private var metadata: URL { root.appendingPathComponent("Metadata", isDirectory: true) }
    private let fm = FileManager.default
    private var cache: [URL: (Date, Reference)] = [:]

    public init(at folder: URL) {
        root = folder.standardizedFileURL.resolvingSymlinksInPath()
    }

    public func open(create: Bool = false) throws {
        if create {
            if fm.fileExists(atPath: root.path) {
                guard try fm.contentsOfDirectory(atPath: root.path).allSatisfy({ $0 == ".DS_Store" })
                else { throw LibraryError.invalidFolder }
            }
            try fm.createDirectory(at: images, withIntermediateDirectories: true)
            try fm.createDirectory(at: metadata, withIntermediateDirectories: true)
        }
        for folder in [images, metadata] {
            let info = try folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard info.isDirectory == true, info.isSymbolicLink != true else { throw LibraryError.invalidFolder }
        }
    }

    public nonisolated func imageURL(_ item: Reference) -> URL {
        root.appendingPathComponent("Images").appendingPathComponent(item.fileName)
    }

    private func recordURL(_ id: String) -> URL {
        metadata.appendingPathComponent(id + ".json")
    }

    private func decode(_ url: URL) throws -> Reference {
        let ref = try JSONDecoder().decode(Reference.self, from: Data(contentsOf: url))
        guard ref.id.count == 64, ref.id.allSatisfy(\.isHexDigit),
              url.lastPathComponent == ref.id + ".json",
              ref.fileName.hasPrefix(ref.id + "."), !ref.fileName.contains("/"),
              ref.fileName == (ref.fileName as NSString).lastPathComponent
        else { throw LibraryError.invalidRecord }
        return ref
    }

    public func scan() throws -> Snapshot {
        try open()
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .ubiquitousItemDownloadingStatusKey,
                                        .ubiquitousItemHasUnresolvedConflictsKey, .isSymbolicLinkKey]
        let files = try fm.contentsOfDirectory(at: metadata, includingPropertiesForKeys: Array(keys))
        var result = Snapshot()
        var fresh: [URL: (Date, Reference)] = [:]
        for url in files {
            if url.lastPathComponent.hasSuffix(".json.icloud") {
                let actual = metadata.appendingPathComponent(String(url.lastPathComponent.dropFirst().dropLast(7)))
                try? fm.startDownloadingUbiquitousItem(at: actual)
                result.pending += 1
                continue
            }
            guard url.pathExtension == "json" else { continue }
            do {
                let values = try url.resourceValues(forKeys: keys)
                guard values.isSymbolicLink != true else { throw LibraryError.invalidRecord }
                if values.ubiquitousItemDownloadingStatus == .notDownloaded {
                    try fm.startDownloadingUbiquitousItem(at: url)
                    result.pending += 1
                    continue
                }
                if values.ubiquitousItemHasUnresolvedConflicts == true { result.unreadable += 1 }
                let item: Reference
                if let (stamp, existing) = cache[url], stamp == values.contentModificationDate {
                    item = existing
                } else {
                    item = try decode(url)
                }
                if let date = values.contentModificationDate { fresh[url] = (date, item) }
                result.items.append(item)
            } catch { result.unreadable += 1 }
        }
        cache = fresh
        result.items.sort { $0.added > $1.added }
        return result
    }

    /// Return nil on duplicate. Use the image type reported by ImageIO, never a user-supplied extension.
    public func add(_ data: Data, title: String) throws -> Reference? {
        try open()
        guard let image = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(image),
              let uti = UTType(type as String), uti.conforms(to: .image),
              let ext = uti.preferredFilenameExtension,
              let properties = CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              CGImageSourceCreateThumbnailAtIndex(image, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: 32
              ] as CFDictionary) != nil else { throw LibraryError.invalidImage }

        let id = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let item = Reference(id: id, fileName: id + "." + ext, added: Date(),
                             width: width, height: height, title: title)
        if fm.fileExists(atPath: recordURL(id).path) {
            let existing = try decode(recordURL(id))
            if existing.trashed { throw LibraryError.duplicateInTrash }
            if !fm.fileExists(atPath: imageURL(existing).path) {
                try data.write(to: imageURL(existing), options: .withoutOverwriting)
            }
            return nil
        }
        let target = imageURL(item)
        if !fm.fileExists(atPath: target.path) {
            try data.write(to: target, options: .atomic)
        }
        try write(item, replacing: nil)
        return item
    }

    public func add(file: URL) throws -> Reference? {
        try add(Data(contentsOf: file), title: file.deletingPathExtension().lastPathComponent)
    }

    public func update(_ item: Reference) throws -> Reference {
        var copy = item
        copy.revision = UUID()
        try write(copy, replacing: item.revision)
        return copy
    }

    private func write(_ item: Reference, replacing revision: UUID?) throws {
        let url = recordURL(item.id)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(item)
        var issue: NSError?
        var result: Result<Void, Error>?
        NSFileCoordinator().coordinate(writingItemAt: url, options: [], error: &issue) { destination in
            result = Result {
                if self.fm.fileExists(atPath: destination.path) {
                    let info = try destination.resourceValues(forKeys: [.ubiquitousItemHasUnresolvedConflictsKey, .isSymbolicLinkKey])
                    guard info.isSymbolicLink != true, info.ubiquitousItemHasUnresolvedConflicts != true,
                          try self.decode(destination).revision == revision else { throw LibraryError.changed }
                } else if revision != nil { throw LibraryError.changed }
                try data.write(to: destination, options: .atomic)
            }
        }
        if let issue { throw issue }
        guard let result else { throw LibraryError.missing }
        try result.get()
        cache[url] = nil
    }
}
