import Foundation

/// Lightweight DispatchSource-based file & directory watcher with debounced callbacks.
public final class FileWatcher {
    private var fileDescriptors: [URL: CInt] = [:]
    private var sources: [URL: DispatchSourceFileSystemObject] = [:]
    private var debounceItems: [URL: DispatchWorkItem] = [:]
    private let queue = DispatchQueue(label: "com.sable.filewatcher", qos: .utility)

    public init() {}

    deinit {
        stopAll()
    }

    public func watch(url: URL, onChange: @escaping @Sendable (URL) -> Void) {
        let standardized = url.standardizedFileURL
        queue.async { [weak self] in
            guard let self else { return }
            if self.sources[standardized] != nil { return }

            let fd = open(standardized.path, O_EVTONLY)
            guard fd >= 0 else { return }

            // Watch actual content/path changes only — omit `.attrib` so Quick Look / Spotlight
            // xattr/last-used metadata touches do not trigger spurious reload loops.
            let mask: DispatchSource.FileSystemEvent = [.write, .rename, .delete, .extend]
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: mask, queue: self.queue)

            source.setEventHandler { [weak self] in
                guard let self else { return }
                let flags = source.data
                self.debounceItems[standardized]?.cancel()
                let work = DispatchWorkItem {
                    onChange(standardized)
                }
                self.debounceItems[standardized] = work
                self.queue.asyncAfter(deadline: .now() + 0.25, execute: work)

                // Re-arm if atomic save replaced the file via rename/delete
                if flags.contains(.rename) || flags.contains(.delete) {
                    self.stopWatchingLocked(url: standardized)
                    self.queue.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                        if FileManager.default.fileExists(atPath: standardized.path) {
                            self?.watch(url: standardized, onChange: onChange)
                        }
                    }
                }
            }

            source.setCancelHandler {
                close(fd)
            }

            self.fileDescriptors[standardized] = fd
            self.sources[standardized] = source
            source.resume()
        }
    }

    public func stopWatching(url: URL) {
        let standardized = url.standardizedFileURL
        queue.async { [weak self] in
            self?.stopWatchingLocked(url: standardized)
        }
    }

    public func syncWatchedURLs(_ urls: Set<URL>, onChange: @escaping @Sendable (URL) -> Void) {
        let normalized = Set(urls.map(\.standardizedFileURL))
        queue.async { [weak self] in
            guard let self else { return }
            for existing in Array(self.sources.keys) where !normalized.contains(existing) {
                self.stopWatchingLocked(url: existing)
            }
            for url in normalized where self.sources[url] == nil {
                DispatchQueue.main.async {
                    self.watch(url: url, onChange: onChange)
                }
            }
        }
    }

    public func stopAll() {
        queue.sync {
            for key in Array(sources.keys) {
                stopWatchingLocked(url: key)
            }
        }
    }

    private func stopWatchingLocked(url: URL) {
        debounceItems[url]?.cancel()
        debounceItems.removeValue(forKey: url)
        if let src = sources.removeValue(forKey: url) {
            src.cancel()
        }
        fileDescriptors.removeValue(forKey: url)
    }
}
