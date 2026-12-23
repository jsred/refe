import RefeCore
import SwiftUI
import ImageIO

extension Notification.Name {
    static let refeImagesChanged = Notification.Name("RefeImagesChanged")
}

actor Loader {
    static let shared = Loader()
    private let cache = NSCache<NSString, CGImage>()
    init() { cache.totalCostLimit = 8 * 1024 * 1024 }

    func purge() { cache.removeAllObjects() }

    func load(_ url: URL, size: Int) -> CGImage? {
        autoreleasepool { decode(url, size: size) }
    }

    private func decode(_ url: URL, size: Int) -> CGImage? {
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
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceThumbnailMaxPixelSize: size,
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary) else { return nil }
        if size <= 512 { cache.setObject(cg, forKey: key, cost: cg.bytesPerRow * cg.height) }
        return cg
    }
}

struct Artwork: View {
    let url: URL
    var preview = false
    @Environment(\.displayScale) private var scale
    @State private var image: CGImage?
    @State private var waiting = false
    @State private var retry = false

    private struct Request: Hashable {
        let url: URL
        let pixels: Int
        let retry: Bool
    }

    var body: some View {
        GeometryReader { box in
            let width = max(box.size.width, box.size.height)
            let pixels = min(preview ? 2304 : 512, max(64, Int(ceil(width * scale / 64)) * 64))
            ZStack {
                if let image {
                    Image(decorative: image, scale: scale).resizable().scaledToFit()
                } else if waiting {
                    Label("Esperando imagen", systemImage: "icloud.and.arrow.down")
                        .font(.caption).foregroundStyle(.secondary)
                        .onReceive(NotificationCenter.default.publisher(for: .refeImagesChanged)) { _ in
                            retry.toggle()
                        }
                }
            }
            .frame(width: box.size.width, height: box.size.height)
            .task(id: Request(url: url, pixels: pixels, retry: retry)) {
                // Skip intermediate sizes during a resize, and cells that scroll straight past.
                if !preview {
                    do { try await Task.sleep(for: .milliseconds(65)) } catch { return }
                }
                let result = await Loader.shared.load(url, size: pixels)
                guard !Task.isCancelled else { return }
                image = result
                waiting = result == nil
            }
            .onDisappear { image = nil }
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
            Artwork(url: url, preview: true).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(18)
        .frame(width: min(1060, (NSScreen.main?.visibleFrame.width ?? 980) - 100),
               height: min(780, (NSScreen.main?.visibleFrame.height ?? 700) - 140))
        .background(Button("") { dismiss() }.keyboardShortcut(.space, modifiers: []).hidden())
    }
}
