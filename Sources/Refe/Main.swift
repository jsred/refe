import AppKit
import SwiftUI
import RefeCore
#if REFE_SPARKLE
import Sparkle
#endif

@main
struct RefeApp: App {
    @StateObject private var store = Store()
    @StateObject private var loginItem = LoginItem()
    #if REFE_SPARKLE
    // A packaged build owns one updater. Initialize it only on explicit user action.
    @MainActor private static let updates = SPUStandardUpdaterController(
        startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil
    )
    #endif

    var body: some Scene {
        Window("Refe", id: "refe") {
            Root()
                .environmentObject(store)
                .frame(minWidth: 840, minHeight: 560)
                .tint(.refe)
                .task {
                    NSApp.setActivationPolicy(.regular)
                    NSApp.activate(ignoringOtherApps: true)
                    await store.restore()
                }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    loginItem.refresh()
                    store.becameActive()
                }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
                    Task { await Loader.shared.purge() }
                }
        }
        .defaultSize(width: 1160, height: 760)
        .commands {
            #if REFE_SPARKLE
            CommandGroup(after: .appInfo) {
                Button("Buscar actualizaciones…") { Self.updates.checkForUpdates(nil) }
                    .disabled(store.busy || store.editing != nil)
            }
            #endif
            CommandGroup(replacing: .appSettings) {
                Toggle("Abrir al iniciar sesión", isOn: Binding(
                    get: { loginItem.isEnabled },
                    set: { enabled in
                        do {
                            try loginItem.setEnabled(enabled)
                        } catch {
                            store.message = "No se pudo cambiar la apertura al iniciar sesión. \(error.localizedDescription)"
                        }
                    }
                ))
            }
            CommandGroup(replacing: .newItem) {
                Button("Crear biblioteca…") { store.choose(create: true) }.keyboardShortcut("n", modifiers: [.command, .shift])
                Button("Abrir biblioteca…") { store.choose(create: false) }.keyboardShortcut("o")
                Divider()
                Button("Importar imágenes…") { store.pickFiles() }.keyboardShortcut("i")
                    .disabled(store.library == nil || store.busy)
                Button("Importar del portapapeles") { store.paste() }.keyboardShortcut("v", modifiers: [.command, .shift])
                    .disabled(store.library == nil || store.busy)
                Button("Exportar filtro para IA…") { store.exportVisible() }.keyboardShortcut("e", modifiers: [.command, .shift])
                    .disabled(store.busy || store.visible.isEmpty || store.section == .trash)
                Button("Actualizar biblioteca") { Task { await store.refresh(manual: true) } }
                    .keyboardShortcut("r").disabled(store.library == nil)
            }
        }
    }
}

extension Color {
    static let refe = Color(red: 0.29, green: 0.34, blue: 0.91)
}

struct Root: View {
    @EnvironmentObject var store: Store
    var body: some View {
        Group {
            if let library = store.library {
                Browser(library: library)
            } else {
                Welcome()
            }
        }
        .sheet(item: $store.editing) { item in EditView(item: item).errorAlert(store) }
        .sheet(item: $store.preview) { item in
            if let url = store.library?.imageURL(item) {
                PreviewImage(url: url, title: item.title)
            }
        }
        .alert("Refe", isPresented: Binding(get: { store.message != nil && store.editing == nil },
                                            set: { if !$0 { store.message = nil } })) {
            Button("Aceptar") {}
        } message: { Text(store.message ?? "") }
    }
}

extension View {
    func errorAlert(_ store: Store) -> some View {
        alert("Refe", isPresented: Binding(get: { store.message != nil },
                                           set: { if !$0 { store.message = nil } })) {
            Button("Aceptar") {}
        } message: { Text(store.message ?? "") }
    }
}

struct Welcome: View {
    @EnvironmentObject var store: Store
    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            ZStack {
                RoundedRectangle(cornerRadius: 16).fill(Color(red: 0.98, green: 0.57, blue: 0.33))
                    .overlay {
                        VStack(spacing: 6) {
                            ForEach(0..<6, id: \.self) { _ in
                                Capsule().fill(.black.opacity(0.83)).frame(width: 88, height: 12)
                            }
                        }.rotationEffect(.degrees(45))
                    }.rotationEffect(.degrees(-18)).offset(x: -85, y: 12)
                RoundedRectangle(cornerRadius: 16).fill(Color(red: 0.8, green: 0.92, blue: 0.61))
                    .overlay {
                        ZStack {
                            ForEach(0..<7, id: \.self) { n in
                                Ellipse().stroke(.black.opacity(0.8), lineWidth: 1.6)
                                    .frame(width: 45, height: 110).rotationEffect(.degrees(Double(n) * 25.7))
                            }
                        }
                    }.rotationEffect(.degrees(17)).offset(x: 85, y: 12)
                RoundedRectangle(cornerRadius: 16).fill(Color.refe)
                    .shadow(color: .black.opacity(0.16), radius: 12, y: 9)
                    .overlay {
                        Text("R").font(.custom("Georgia-BoldItalic", size: 102)).foregroundStyle(.white)
                            .offset(x: -4, y: -3)
                    }.rotationEffect(.degrees(-4)).offset(y: -5)
            }.frame(width: 134, height: 164).padding(.bottom, 52)
            Text("Refe").font(.system(size: 40, weight: .bold, design: .rounded))
            Text("Tu biblioteca de referencias visuales.")
                .font(.title3).foregroundStyle(.secondary).padding(.top, 5)
            HStack(spacing: 12) {
                if let folder = store.cloudFolder {
                    let exists = FileManager.default.fileExists(atPath: folder.path)
                    Button {
                        Task { await store.connect(folder, create: !exists) }
                    } label: {
                        Label(exists ? "Abrir en iCloud Drive" : "Crear en iCloud Drive", systemImage: "icloud")
                    }.buttonStyle(.borderedProminent)
                    Button("Crear en otra carpeta…") { store.choose(create: true) }
                } else {
                    Button("Crear biblioteca…") { store.choose(create: true) }
                        .buttonStyle(.borderedProminent)
                }
                Button("Abrir biblioteca…") { store.choose(create: false) }
            }.controlSize(.large).padding(.vertical, 26).disabled(store.busy)
            Label("Elegí iCloud Drive para usar la misma biblioteca en tus Macs.", systemImage: "icloud")
                .foregroundStyle(.secondary)
            Spacer()
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RadialGradient(colors: [.refe.opacity(0.095), .clear], center: UnitPoint(x: 0.5, y: 0.33), startRadius: 0, endRadius: 420))
    }
}
