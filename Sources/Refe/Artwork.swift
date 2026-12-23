import RefeCore
import SwiftUI
import ImageIO

private actor Loader {
    static let shared = Loader()
    private let cache = NSCache<NSString, NSImage>()
    init() { cache.totalCostLimit = 128 * 1024 * 1024 }

    func load(_ url: URL, size: Int) -> NSImage? {
        let key = "\(url.path)-\(size)" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        guard !Task.isCancelled else { return nil }
        if let values = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey, .isSymbolicLinkKey]) {
            if values.isSymbolicLink == true { return nil }
            if values.ubiquitousItemDownloadingStatus == .notDownloaded {
                try? FileManager.default.startDownloadingUbiquitousItem(at: url)
                return nil
            }
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceThumbnailMaxPixelSize: size,
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary) else { return nil }
        let image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        if size <= 1024 { cache.setObject(image, forKey: key, cost: cg.bytesPerRow * cg.height) }
        return image
    }
}

struct Artwork: View {
    let url: URL
    var size = 720
    @State private var image: NSImage?
    @State private var waiting = false
    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image).resizable().scaledToFit()
            } else if waiting {
                Label("Esperando imagen", systemImage: "icloud.and.arrow.down")
                    .font(.caption).foregroundStyle(.secondary)
            } else { ProgressView().controlSize(.small) }
        }
        .task(id: url) {
            image = nil
            waiting = false
            while !Task.isCancelled {
                if let result = await Loader.shared.load(url, size: size) {
                    if !Task.isCancelled { image = result }
                    return
                }
                waiting = true
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }
}

struct PreviewImage: View {
    let url: URL
    let title: String
    @Environment(\.dismiss) var dismiss
    var body: some View {
        VStack {
            HStack {
                Text(title).lineLimit(1).font(.headline)
                Spacer()
                Button("Cerrar") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Artwork(url: url, size: 3200).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(18)
        .frame(width: min(1060, (NSScreen.main?.visibleFrame.width ?? 980) - 100),
               height: min(780, (NSScreen.main?.visibleFrame.height ?? 700) - 140))
        .background(Button("") { dismiss() }.keyboardShortcut(.space, modifiers: []).hidden())
    }
}
