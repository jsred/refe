import Foundation

public enum ExportError: LocalizedError, Equatable {
    case unavailable(String)
    case empty
    public var errorDescription: String? {
        switch self {
        case .unavailable(let title): return "Descargá «\(title)» desde iCloud Drive antes de exportar."
        case .empty: return "No hay referencias para exportar."
        }
    }
}

extension Library {
    /// Build a portable selection with relative paths, without exposing the rest of the library.
    public func export(_ selection: [Reference], to destination: URL) throws {
        let items = selection.filter { !$0.trashed }
        guard !items.isEmpty else { throw ExportError.empty }
        let fm = FileManager.default
        let temporary = destination.deletingLastPathComponent().appendingPathComponent(".refe-" + UUID().uuidString)
        try fm.createDirectory(at: temporary, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: temporary) }
        var text = "# Referencias visuales\n\n"
        for (index, item) in items.enumerated() {
            let url = imageURL(item)
            guard let values = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey, .isRegularFileKey, .isSymbolicLinkKey]),
                  values.isRegularFile == true, values.isSymbolicLink != true,
                  values.ubiquitousItemDownloadingStatus != .notDownloaded else {
                try? fm.startDownloadingUbiquitousItem(at: url)
                throw ExportError.unavailable(item.title)
            }
            let name = "ref-\(index + 1)." + url.pathExtension
            try fm.copyItem(at: url, to: temporary.appendingPathComponent(name))
            text += "## \(index+1). \(item.title)\n\n![Referencia \(index+1)](\(name))\n\n"
            if !item.tags.isEmpty { text += "Etiquetas · \(item.tags.joined(separator: ", "))\n\n" }
            if !item.source.isEmpty { text += "Origen · \(item.source)\n\n" }
            if !item.notes.isEmpty { text += item.notes + "\n\n" }
        }
        try text.write(to: temporary.appendingPathComponent("REFERENCIAS.md"), atomically: true, encoding: .utf8)
        try fm.moveItem(at: temporary, to: destination)
    }
}
