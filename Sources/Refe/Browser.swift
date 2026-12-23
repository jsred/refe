import SwiftUI
import RefeCore

struct Browser: View {
    let library: Library
    @EnvironmentObject var store: Store
    @State private var targeted = false
    @AppStorage("cellSize") var cellSize = 210.0
    @State private var inspector = true

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                List(selection: $store.section) {
                    Section("Biblioteca") {
                        ForEach([SectionID.all, .favorites, .untagged, .trash], id: \.self) { filter in
                            Label(filter.title, systemImage: filter.symbol)
                                .badge(store.items.filter(filter.includes).count).tag(filter)
                        }
                    }
                    Section("Etiquetas") {
                        if store.tags.isEmpty { Text("Sin etiquetas todavía").foregroundStyle(.secondary).font(.callout) }
                        ForEach(store.tags, id: \.self) { name in
                            Label(name, systemImage: "tag").tag(SectionID.tag(name))
                        }
                    }
                }
                Divider()
                Menu {
                    Button("Mostrar en Finder") { NSWorkspace.shared.open(library.root) }
                    Button("Abrir otra biblioteca…") { store.choose(create: false) }
                    Button("Crear biblioteca…") { store.choose(create: true) }
                } label: {
                    Label(library.root.lastPathComponent, systemImage: "folder").lineLimit(1)
                }.menuStyle(.borderlessButton).padding(14)
            }.navigationSplitViewColumnWidth(min: 170, ideal: 210, max: 280)
        } detail: {
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    if !store.warning.isEmpty {
                        Label(store.warning, systemImage: "exclamationmark.triangle").padding(8)
                    }
                    grid
                    Divider()
                    HStack {
                        if store.busy { ProgressView().controlSize(.small) }
                        Text(store.status.isEmpty ? (store.visible.count == 1 ? "1 imagen" : "\(store.visible.count) imágenes") : store.status).lineLimit(1)
                        Spacer()
                        Image(systemName: "square.grid.3x3")
                        Slider(value: $cellSize, in: 130...280).frame(width: 100).controlSize(.small)
                            .accessibilityLabel("Tamaño de miniatura")
                        Image(systemName: "square.grid.2x2")
                    }.padding(.horizontal, 16).frame(height: 35).font(.caption).foregroundStyle(.secondary)
                }
                if inspector, let current = store.current {
                    Divider()
                    Inspector(item: current, url: library.imageURL(current)).frame(width: 245)
                }
            }
            .navigationTitle(store.section?.title ?? "Biblioteca")
            .toolbar {
                ToolbarItemGroup {
                    Button { store.pickFiles() } label: { Label("Importar", systemImage: "plus") }
                        .help("Importar imágenes (⌘I)").disabled(store.busy)
                    Button { store.paste() } label: { Label("Pegar imagen", systemImage: "clipboard") }
                        .help("Importar del portapapeles (⇧⌘V)").disabled(store.busy)
                    Button { store.exportVisible() } label: { Label("Exportar referencias", systemImage: "square.and.arrow.up") }
                        .help("Exportar filtro actual con notas para IA").disabled(store.busy || store.visible.isEmpty || store.section == .trash)
                    Button { inspector.toggle() } label: { Label("Información", systemImage: "sidebar.right") }
                        .help("Mostrar u ocultar información")
                }
            }
            .searchable(text: $store.query, placement: .toolbar, prompt: "Buscar referencias")
            .onChange(of: store.section) { _, _ in resetSelection() }
            .onChange(of: store.query) { _, _ in resetSelection() }
            .dropDestination(for: URL.self) { urls, _ in
                let files = urls.filter(\.isFileURL)
                guard !files.isEmpty, !store.busy else { return false }
                store.ingest(files)
                return true
            } isTargeted: { targeted = $0 }
            .overlay {
                if targeted {
                    RoundedRectangle(cornerRadius: 12).stroke(Color.refe, lineWidth: 3)
                        .background(Color.refe.opacity(0.08)).padding(8).allowsHitTesting(false)
                }
            }
        }
    }

    func resetSelection() {
        if !store.visible.contains(where: { $0.id == store.selected }) { store.selected = nil }
        store.status = ""
    }

    @ViewBuilder var grid: some View {
        let results = store.visible
        if results.isEmpty {
            if !store.query.isEmpty {
                ContentUnavailableView.search(text: store.query)
            } else if store.section == .all {
                ContentUnavailableView {
                    Label("Tu primera referencia", systemImage: "photo.on.rectangle.angled")
                } description: {
                    Text("Arrastrá imágenes acá o pegalas con ⇧⌘V.")
                } actions: {
                    Button("Importar imágenes…") { store.pickFiles() }.buttonStyle(.borderedProminent)
                }
            } else { ContentUnavailableView("Sin imágenes", systemImage: store.section?.symbol ?? "photo") }
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: cellSize), spacing: 18)], spacing: 22) {
                        ForEach(results) { item in
                            card(item).id(item.id)
                        }
                    }.padding(20).id(store.refreshID)
                }.focusable().focusEffectDisabled()
                .onKeyPress(.space) {
                    guard let item = store.current else { return .ignored }
                    store.preview = item
                    return .handled
                }
                .onChange(of: store.selected) { _, next in
                    if let next { proxy.scrollTo(next) }
                }
            }
        }
    }

    func card(_ item: Reference) -> some View {
        let selected = store.selected == item.id
        let url = library.imageURL(item)
        return VStack(spacing: 9) {
            Color.primary.opacity(0.045).aspectRatio(1.28, contentMode: .fit)
                .overlay { Artwork(url: url) }
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(selected ? Color.refe : .primary.opacity(0.08), lineWidth: selected ? 3 : 1) }
            HStack {
                Text(item.title).lineLimit(1).truncationMode(.middle).font(.system(size: 12, weight: .medium))
                Spacer(minLength: 0)
                if item.favorite { Image(systemName: "heart.fill").foregroundStyle(.pink) }
            }.padding(.horizontal, 2)
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { store.selected = item.id; store.preview = item }
        .onTapGesture { store.selected = item.id }
        .contextMenu { ItemActions(item: item, url: url) }
        .draggable(url)
        .accessibilityAddTraits(.isButton)
    }
}

struct ItemActions: View {
    @EnvironmentObject var store: Store
    let item: Reference
    let url: URL
    var body: some View {
        Button { store.preview = item } label: { Label("Vista previa", systemImage: "eye") }
        Button { store.editing = item } label: { Label("Editar detalles", systemImage: "pencil") }
        Button {
            var copy = item
            copy.favorite.toggle()
            store.save(copy)
        } label: {
            Label(item.favorite ? "Quitar de favoritas" : "Agregar a favoritas", systemImage: item.favorite ? "heart.fill" : "heart")
        }
        Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label: {
            Label("Mostrar en Finder", systemImage: "folder")
        }
        Divider()
        Button {
            var copy = item
            copy.trashed.toggle()
            store.save(copy)
        } label: {
            Label(item.trashed ? "Restaurar" : "Mover a la papelera", systemImage: item.trashed ? "arrow.uturn.backward" : "trash")
        }
    }
}

struct Inspector: View {
    @EnvironmentObject var store: Store
    let item: Reference
    let url: URL
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(item.title).font(.title3.bold()).textSelection(.enabled)
                Text("\(item.width) × \(item.height)  ·  \(url.pathExtension.uppercased())")
                    .foregroundStyle(.secondary).monospacedDigit()
                HStack {
                    Button("Editar detalles") { store.editing = item }
                    Spacer()
                    Button {
                        var copy = item
                        copy.favorite.toggle()
                        store.save(copy)
                    } label: {
                        Image(systemName: item.favorite ? "heart.fill" : "heart").foregroundStyle(item.favorite ? .pink : .secondary)
                    }.help("Alternar favorita")
                    Menu { ItemActions(item: item, url: url) } label: { Image(systemName: "ellipsis") }
                        .menuIndicator(.hidden).fixedSize()
                }.disabled(store.busy)
                Divider()
                field("Etiquetas", item.tags.joined(separator: ", "))
                field("Notas", item.notes)
                if let link = URL(string: item.source), ["https", "http"].contains(link.scheme?.lowercased()) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Origen").font(.headline)
                        Link(item.source, destination: link).lineLimit(3)
                    }
                } else { field("Origen", item.source) }
                field("Importada", item.added.formatted(date: .abbreviated, time: .shortened))
            }.frame(maxWidth: .infinity, alignment: .leading).padding(18)
        }
    }
    func field(_ name: String, _ content: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(name).font(.headline)
            Text(content.isEmpty ? "—" : content).foregroundStyle(.secondary).textSelection(.enabled)
        }
    }
}

struct EditView: View {
    @EnvironmentObject var store: Store
    @State var item: Reference
    @State private var tags = ""
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Editar referencia").font(.title2.bold())
            Form {
                TextField("Título", text: $item.title)
                TextField("Etiquetas", text: $tags, prompt: Text("Tipografía, Editorial, Web"))
                TextField("Origen", text: $item.source, prompt: Text("https://…"))
                TextField("Notas", text: $item.notes, prompt: Text("¿Qué te interesa de este diseño?"), axis: .vertical)
                    .lineLimit(4...9)
            }.textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button("Cancelar") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Guardar") {
                    item.tags = Reference.tags(from: tags)
                    store.save(item, dismiss: true)
                }.keyboardShortcut(.defaultAction).disabled(store.busy || item.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.padding(24).frame(width: 465).onAppear { tags = item.tags.joined(separator: ", ") }
    }
}
