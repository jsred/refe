import Foundation
import Testing
import RefeCore
import AppKit

private func sample() throws -> Data {
    let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 48, pixelsHigh: 26,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    return try #require(bitmap.representation(using: .png, properties: [:]))
}

private func temporaryRoot() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
}

@Test func roundTrip() async throws {
    let root = temporaryRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let library = Library(at: root)
    try await library.open(create: true)
    let data = try sample()
    let first = try await library.add(data, title: "Portada")
    var item = try #require(first)
    #expect(item.width == 48 && item.height == 26)
    #expect(try Data(contentsOf: library.imageURL(item)) == data)
    let duplicate = try await library.add(data, title: "Otra copia")
    #expect(duplicate == nil)
    item.notes = "Composición geométrica"
    item.favorite = true
    item.tags = Reference.tags(from: " Web, web, , Editorial ")
    #expect(item.tags == ["Web", "Editorial"])
    let saved = try await library.update(item)
    let snapshot = try await Library(at: root).scan()
    #expect(snapshot.items == [saved])
    #expect(saved.matches("composicion Web"))
    #expect(!saved.matches("composicion marca"))
}

@Test func competingEditsAndRestore() async throws {
    let root = temporaryRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let a = Library(at: root), b = Library(at: root)
    try await a.open(create: true)
    let first = try await a.add(sample(), title: "Original")
    var copy = try #require(first)
    let stale = try await b.scan().items[0]
    copy.trashed = true
    var trashed = try await a.update(copy)
    await #expect(throws: LibraryError.changed) { try await b.update(stale) }
    await #expect(throws: LibraryError.duplicateInTrash) { try await b.add(sample(), title: "Copia") }
    trashed.trashed = false
    let restored = try await b.update(trashed)
    let refreshed = try await a.scan()
    #expect(refreshed.items == [restored])
}

@Test func badInputAndMissingLibrary() async throws {
    let root = temporaryRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let library = Library(at: root)
    await #expect(throws: (any Error).self) { try await library.scan() }
    #expect(!FileManager.default.fileExists(atPath: root.path))
    try await library.open(create: true)
    await #expect(throws: LibraryError.invalidFolder) { try await library.open(create: true) }
    await #expect(throws: LibraryError.invalidImage) { try await library.add(Data("oops".utf8), title: "x") }
    _ = try await library.add(sample(), title: "Valid")
    try Data("oops".utf8).write(to: root.appendingPathComponent("Metadata/corrupt.json"))
    let snapshot = try await library.scan()
    #expect(snapshot.items.count == 1 && snapshot.unreadable == 1)
}

@Test func exportRespectsSelectionAndExistingFiles() async throws {
    let root = temporaryRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let library = Library(at: root)
    try await library.open(create: true)
    let first = try await library.add(sample(), title: "Portada")
    var item = try #require(first)
    item.notes = "Usar la composición"
    let folder = root.appendingPathComponent("Export")
    try await library.export([item], to: folder)
    let markdown = try String(contentsOf: folder.appendingPathComponent("REFERENCIAS.md"), encoding: .utf8)
    #expect(markdown.contains(item.notes) && markdown.contains("ref-1.png"))
    #expect(!markdown.contains(root.path))
    await #expect(throws: (any Error).self) { try await library.export([item], to: folder) }
    item.trashed = true
    await #expect(throws: ExportError.empty) { try await library.export([item], to: folder) }
}

@Test @MainActor func filesystemChangesWakeTheLibrary() async throws {
    let root = temporaryRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let library = Library(at: root)
    try await library.open(create: true)
    var received: LibraryWatcher.Changes = []
    let watcher = try #require(LibraryWatcher(root: library.root, ignoreSelf: false) { changes in
        received.formUnion(changes)
    })
    defer { withExtendedLifetime(watcher) {} }
    // Allow the file events daemon to flush any setup events before the actual test.
    try await Task.sleep(for: .seconds(1))
    received = []
    try sample().write(to: root.appendingPathComponent("Images/test.png"))
    for _ in 0..<50 where !received.contains(.images) { try await Task.sleep(for: .milliseconds(100)) }
    #expect(received == .images)
    received = []
    try Data("{}".utf8).write(to: root.appendingPathComponent("Metadata/test.json"), options: .atomic)
    for _ in 0..<50 where !received.contains(.metadata) { try await Task.sleep(for: .milliseconds(100)) }
    #expect(received.contains(.metadata))
}
