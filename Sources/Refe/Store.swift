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
    private var items = [Reference]()
    @Published var section: SectionID? = .all { didSet { if section != oldValue { filter() } } }
    @Published var query = "" { didSet { if query != oldValue { filter() } } }
    @Published var selected: String?
    @Published var message: String?
    @Published var status = ""
    @Published var warning = ""
    @Published var busy = false
    @Published var editing: Reference?
    @Published var preview: Reference?
    @Published var refreshID = UUID()
    private var watcher: LibraryWatcher?
    private var pending: LibraryWatcher.Changes = []
    private var scanning = false
    private var scheduled: Task<Void, Never>?
    private let key = "libraryPath"
    private(set) var visible = [Reference]()
    private(set) var counts = [SectionID: Int]()
    private(set) var tags = [String]()
    var current: Reference? {
        guard let selected else { return nil }
        return items.first { $0.id == selected }
    }

    private func filter() {
        let terms = query.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let scope = section ?? .all
        if terms.isEmpty, scope == .all, counts[.trash] == nil {
            visible = items
        } else {
            visible = items.filter { scope.includes($0) && $0.matches(terms: terms) }
        }
    }

    private func rebuild() {
        objectWillChange.send()
        var names = Set<String>()
        counts.removeAll(keepingCapacity: true)
        for item in items {
            if item.trashed { counts[.trash, default: 0] += 1; continue }
            counts[.all, default: 0] += 1
            if item.favorite { counts[.favorites, default: 0] += 1 }
            if item.tags.isEmpty { counts[.untagged, default: 0] += 1 }
            names.formUnion(item.tags)
        }
        tags = names.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        if case .tag(let tag) = section, !names.contains(tag) { section = .all }
        else { filter() }
        if let selected, !visible.contains(where: { $0.id == selected }) { self.selected = nil }
    }

    func becameActive() {
        if watcher == nil, library != nil { pending = .all }
        scheduleChanges()
    }

    // Keep a single pending batch across app deactivation and in-flight writes.
    private func scheduleChanges() {
        guard !pending.isEmpty, !busy, !scanning, NSApp.isActive else { return }
        scheduled?.cancel()
        scheduled = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
            guard let self, !busy, !scanning, NSApp.isActive else { return }
            let changes = pending
            pending = []
            if changes.contains(.images) { NotificationCenter.default.post(name: .refeImagesChanged, object: nil) }
            if changes.contains(.metadata) { await refresh() }
        }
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
        defer { busy = false; scheduleChanges() }
        let next = Library(at: root)
        do {
            if create { try await next.open(create: true) }
            let observer = LibraryWatcher(root: next.root) { [weak self, weak next] changes in
                guard let self, let next, self.library === next || self.busy else { return }
                self.pending.formUnion(changes)
                self.scheduleChanges()
            }
            let snapshot = try await next.scan()
            watcher = observer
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
        if items != snapshot.items { items = snapshot.items; rebuild() }
        var notices = [String]()
        if snapshot.pending > 0 { notices.append("Descargando \(snapshot.pending) fichas de iCloud") }
        if snapshot.unreadable > 0 { notices.append("Revisá \(snapshot.unreadable) fichas en Metadata con errores o conflictos") }
        let notice = notices.joined(separator: " · ")
        if warning != notice { warning = notice }
    }

    func refresh(manual: Bool = false) async {
        guard let library, !scanning, !busy else { return }
        scanning = true
        defer { scanning = false; scheduleChanges() }
        do {
            let snapshot = try await library.scan()
            guard library === self.library else { return }
            guard !busy else {
                // A local write started during this scan. Reconcile after it completes.
                pending.insert(.metadata)
                return
            }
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
            defer { busy = false; scheduleChanges() }
            var duplicates = 0
            var imported = [Reference]()
            var failures = [String]()
            let total = bytes == nil ? files.count : 1
            for i in 0..<total {
                if i % 20 == 0 { status = "Importando \(i+1) de \(total)…" }
                do {
                    let item: Reference?
                    if let bytes {
                        item = try await library.add(bytes, title: "Captura " + Date.now.formatted())
                    } else {
                        item = try await library.add(file: files[i])
                    }
                    if let item { imported.append(item) } else { duplicates += 1 }
                } catch {
                    let name = bytes == nil ? files[i].lastPathComponent : "Portapapeles"
                    failures.append(name + " · " + error.localizedDescription)
                }
            }
            if let latest = imported.last {
                let ids = Set(imported.map(\.id))
                items.removeAll { ids.contains($0.id) }
                items.insert(contentsOf: imported.reversed(), at: 0)
                section = .all
                query = ""
                rebuild()
                selected = latest.id
            }
            if duplicates > 0 { NotificationCenter.default.post(name: .refeImagesChanged, object: nil) }
            status = "\(imported.count) importadas · \(duplicates) repetidas"
            if !failures.isEmpty { message = failures.prefix(5).joined(separator: "\n") }
        }
    }

    func save(_ item: Reference, dismiss: Bool = false) {
        guard let library, !busy else { return }
        busy = true
        Task {
            defer { busy = false; scheduleChanges() }
            do {
                let saved = try await library.update(item)
                if dismiss { editing = nil }
                if let index = items.firstIndex(where: { $0.id == saved.id }) {
                    items[index] = saved
                    rebuild()
                } else { pending.insert(.metadata) }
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
            defer { busy = false; scheduleChanges() }
            do {
                try await library.export(selection, to: destination)
                status = "Exportadas · \(selection.count)"
                NSWorkspace.shared.open(destination)
            } catch { status = ""; message = error.localizedDescription }
        }
    }
}
