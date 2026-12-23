import Foundation
import CoreServices

/// FSEvents coalesces bursts of writes, including iCloud downloads and atomic replacements.
/// Locally initiated edits are already applied by the store.
public final class LibraryWatcher {
    public struct Changes: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let metadata = Changes(rawValue: 1)
        public static let images = Changes(rawValue: 2)
        public static let all: Changes = [.metadata, .images]
    }

    private final class Handler {
        let notify: @MainActor (Changes) -> Void
        init(_ notify: @escaping @MainActor (Changes) -> Void) { self.notify = notify }
    }

    private let stream: FSEventStreamRef

    @MainActor public init?(root: URL, ignoreSelf: Bool = true,
                            notify: @escaping @MainActor (Changes) -> Void) {
        let handler = Handler(notify)
        var context = FSEventStreamContext(
            version: 0, info: Unmanaged.passUnretained(handler).toOpaque(),
            retain: { pointer in
                UnsafeRawPointer(Unmanaged<Handler>.fromOpaque(pointer!).retain().toOpaque())
            },
            release: { pointer in Unmanaged<Handler>.fromOpaque(pointer!).release() },
            copyDescription: nil
        )
        let callback: FSEventStreamCallback = { _, info, count, paths, flags, _ in
            guard let info else { return }
            let handler = Unmanaged<Handler>.fromOpaque(info).takeUnretainedValue()
            let events = Unmanaged<NSArray>.fromOpaque(paths).takeUnretainedValue()
            var changes: Changes = []
            for i in 0..<count {
                if flags[i] & UInt32(kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagRootChanged) != 0 {
                    changes = .all
                    break
                }
                guard let path = events[i] as? String else { continue }
                switch (path as NSString).deletingLastPathComponent.split(separator: "/").last {
                case "Images": changes.insert(.images)
                case "Metadata": changes.insert(.metadata)
                default: changes = .all
                }
                if changes == .all { break }
            }
            MainActor.assumeIsolated { handler.notify(changes) }
        }
        let flags = kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents
            | kFSEventStreamCreateFlagWatchRoot | (ignoreSelf ? kFSEventStreamCreateFlagIgnoreSelf : 0)
        guard let stream = withExtendedLifetime(handler, {
            FSEventStreamCreate(nil, callback, &context, [root.path] as CFArray,
                                FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.5, UInt32(flags))
        }) else { return nil }
        FSEventStreamSetDispatchQueue(stream, .main)
        guard FSEventStreamStart(stream) else {
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            return nil
        }
        self.stream = stream
    }

    deinit {
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }
}
