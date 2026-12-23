import AppKit
import RefeCore
import SwiftUI
import UniformTypeIdentifiers

enum SectionID: Hashable {
    case all, favorites, untagged, trash, tag(String)
    var title: String {
        switch self {
        case .all: "Todas las imágenes"
        case .favorites: "Favoritas"
        case .untagged: "Sin etiquetas"
        case .trash: "Papelera"
        case .tag(let name): name
        }
    }
    var symbol: String {
        switch self {
        case .all: "square.grid.2x2"
        case .favorites: "heart"
        case .untagged: "tag.slash"
        case .trash: "trash"
        case .tag: "tag"
        }
    }
    func includes(_ item: Reference) -> Bool {
        if self == .trash { return item.trashed }
        guard !item.trashed else { return false }
        switch self {
        case .all: return true
        case .favorites: return item.favorite
        case .untagged: return item.tags.isEmpty
        case .tag(let tag): return item.tags.contains(tag)
        case .trash: return false
        }
    }
}

@MainActor final class Store: ObservableObject {
    @Published var library: Library?
    @Published var items = [Reference]()
    @Published var section: SectionID? = .all
    @Published var query = ""
    @Published var selected: String?
    @Published var message: String?
    @Published var status = ""
    @Published var warning = ""
    @Published var busy = false
    @Published var editing: Reference?
    @Published var preview: Reference?
    @Published var refreshID = UUID()
    private var scanning = false
    private let key = "libraryPath"
    var current: Reference? { items.first { $0.id == selected } }
    var visible: [Reference] {
        items.filter { (section ?? .all).includes($0) && $0.matches(query) }
    }
    var tags: [String] {
        Set(items.filter { !$0.trashed }.flatMap(\.tags)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    func restore() async {
        if library == nil, let path = UserDefaults.standard.string(forKey: key) {
            await connect(URL(fileURLWithPath: path), create: false)
        }
    }

    // Only offer the standard Finder shortcut when macOS confirms a live iCloud folder.
    // The regular folder picker remains available for custom locations.
    var cloudFolder: URL? {
        let fm = FileManager.default
        let drive = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")
        guard fm.ubiquityIdentityToken != nil, fm.isUbiquitousItem(at: drive),
              fm.isWritableFile(atPath: drive.path) else { return nil }
        return drive.appendingPathComponent("Refe Library", isDirectory: true)
    }

    func choose(create: Bool) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = create
        panel.prompt = create ? "Crear acá" : "Abrir"
        panel.message = create
            ? "Se creará una carpeta «Refe Library» en la ubicación que elijas. Elegí iCloud Drive para compartirla entre tus Macs."
            : "Elegí la carpeta de Refe que contiene Images y Metadata."
        if panel.runModal() == .OK, let url = panel.url {
            Task { await connect(create ? url.appendingPathComponent("Refe Library") : url, create: create) }
        }
    }

    func connect(_ root: URL, create: Bool) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        let next = Library(at: root)
        do {
            if create { try await next.open(create: true) }
            let snapshot = try await next.scan()
            library = next
            selected = nil
            section = .all
            query = ""
            status = ""
            apply(snapshot)
            UserDefaults.standard.set(next.root.path, forKey: key)
        } catch {
            message = "No se pudo abrir \(root.lastPathComponent). \(error.localizedDescription)"
        }
    }

    private func apply(_ snapshot: Snapshot) {
        if items != snapshot.items { items = snapshot.items }
        var notices = [String]()
        if snapshot.pending > 0 { notices.append("Descargando \(snapshot.pending) fichas de iCloud") }
        if snapshot.unreadable > 0 { notices.append("Revisá \(snapshot.unreadable) fichas en Metadata con errores o conflictos") }
        let notice = notices.joined(separator: " · ")
        if warning != notice { warning = notice }
        if let selected, !items.contains(where: { $0.id == selected }) { self.selected = nil }
        if case .tag(let tag) = section, !tags.contains(tag) { section = .all }
    }

    func refresh(manual: Bool = false) async {
        guard let library, !scanning, !busy else { return }
        scanning = true
        defer { scanning = false }
        do {
            let snapshot = try await library.scan()
            guard library === self.library, !busy else { return }
            apply(snapshot)
            if manual { refreshID = UUID(); status = "Biblioteca actualizada" }
        } catch {
            if library === self.library { warning = error.localizedDescription }
        }
    }

    func pickFiles() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        panel.prompt = "Importar"
        if panel.runModal() == .OK { ingest(panel.urls) }
    }

    func paste() {
        let board = NSPasteboard.general
        if let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            ingest(urls)
        } else if let bytes = board.data(forType: .png) ?? board.data(forType: .tiff) {
            ingest([], bytes: bytes)
        } else { message = "Copiá una imagen al portapapeles y volvé a intentar." }
    }

    func ingest(_ files: [URL], bytes: Data? = nil) {
        guard let library, !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            var added = 0, duplicates = 0
            var latest: Reference?
            var failures = [String]()
            let total = bytes == nil ? files.count : 1
            for i in 0..<total {
                status = "Importando \(i+1) de \(total)…"
                do {
                    let item: Reference?
                    if let bytes {
                        item = try await library.add(bytes, title: "Captura " + Date.now.formatted())
                    } else {
                        item = try await library.add(file: files[i])
                    }
                    if let item { latest = item; added += 1 } else { duplicates += 1 }
                } catch {
                    let name = bytes == nil ? files[i].lastPathComponent : "Portapapeles"
                    failures.append(name + " · " + error.localizedDescription)
                }
            }
            do { apply(try await library.scan()) } catch { failures.append(error.localizedDescription) }
            if let latest { section = .all; query = ""; selected = latest.id }
            status = "\(added) importadas · \(duplicates) repetidas"
            if !failures.isEmpty { message = failures.prefix(5).joined(separator: "\n") }
        }
    }

    func save(_ item: Reference, dismiss: Bool = false) {
        guard let library, !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                _ = try await library.update(item)
                if dismiss { editing = nil }
                apply(try await library.scan())
                if !visible.contains(where: { $0.id == selected }) { selected = nil }
                status = "Cambios guardados"
            } catch {
                if let snapshot = try? await library.scan() { apply(snapshot) }
                message = error.localizedDescription
            }
        }
    }
}

extension Store {
    func exportVisible() {
        guard let library, !busy else { return }
        let selection = visible.filter { !$0.trashed }
        guard !selection.isEmpty else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Exportar (\(selection.count))"
        panel.message = "Se copiarán las \(selection.count) imágenes del filtro actual, con sus notas, etiquetas y enlaces, en una carpeta nueva. No se enviará nada a un servicio de IA."
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        let clock = DateFormatter()
        clock.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let destination = folder.appendingPathComponent("Refe " + clock.string(from: Date()))
        busy = true
        status = "Exportando…"
        Task {
            defer { busy = false }
            do {
                try await library.export(selection, to: destination)
                status = "Exportadas · \(selection.count)"
                NSWorkspace.shared.open(destination)
            } catch { status = ""; message = error.localizedDescription }
        }
    }
}
