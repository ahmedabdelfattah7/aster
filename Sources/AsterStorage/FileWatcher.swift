import Foundation

/// Calls `onChange` (on the main queue) whenever a file is saved.
///
/// Uses kqueue for instant updates. Many editors save by writing a new file
/// and renaming it over the old one, which ends the watch, so on delete or
/// rename the watcher re-attaches. A slow modification-date poll backs it up.
public final class FileWatcher {
    public let url: URL
    private let onChange: () -> Void
    private var source: DispatchSourceFileSystemObject?
    private var pollTimer: Timer?
    private var lastModified: Date?
    private var pending: DispatchWorkItem?

    public init(url: URL, onChange: @escaping () -> Void) {
        self.url = url
        self.onChange = onChange
    }

    deinit { stop() }

    public func start() {
        lastModified = modificationDate()
        attach()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in self?.poll() }
        pollTimer?.tolerance = 5
    }

    public func stop() {
        source?.cancel()
        source = nil
        pollTimer?.invalidate()
        pollTimer = nil
        pending?.cancel()
    }

    private func modificationDate() -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    private func poll() {
        if source == nil { attach() }
        if modificationDate() != lastModified { fire() }
    }

    private func fire() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.lastModified = self.modificationDate()
            self.onChange()
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }

    private func attach(attempt: Int = 0) {
        source?.cancel()
        source = nil
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else {
            if attempt < 10 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.attach(attempt: attempt + 1) }
            }
            return
        }
        let src = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd, eventMask: [.write, .extend, .delete, .rename, .attrib], queue: .main
        )
        src.setEventHandler { [weak self, weak src] in
            guard let self, let flags = src?.data else { return }
            if flags.contains(.delete) || flags.contains(.rename) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in self?.attach() }
            }
            self.fire()
        }
        src.setCancelHandler { close(fd) }
        src.resume()
        source = src
    }
}

/// A JSON file decoded into `T`, created from defaults on first run and
/// reloaded whenever it changes. If an edit breaks the JSON, the last good
/// value stays in use and `error` explains what's wrong.
public final class JSONConfigFile<T: Decodable & Equatable> {
    public let url: URL
    public private(set) var value: T?
    public private(set) var error: String?
    public var onChange: ((T) -> Void)?

    private let defaultContents: () -> Data?
    private var watcher: FileWatcher?

    public init(url: URL, defaultContents: @escaping () -> Data?) {
        self.url = url
        self.defaultContents = defaultContents
    }

    public func start() {
        ensureExists()
        reload()
        watcher = FileWatcher(url: url) { [weak self] in self?.reload() }
        watcher?.start()
    }

    public func stop() {
        watcher?.stop()
        watcher = nil
    }

    public func ensureExists() {
        guard !FileManager.default.fileExists(atPath: url.path), let data = defaultContents() else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    public func reload() {
        do {
            let decoded = try JSONDecoder().decode(T.self, from: Data(contentsOf: url))
            error = nil
            if decoded != value {
                value = decoded
                onChange?(decoded)
            }
        } catch let DecodingError.dataCorrupted(context) {
            error = "\(url.lastPathComponent) isn't valid JSON: \((context.underlyingError as NSError?)?.userInfo[NSDebugDescriptionErrorKey] ?? context.debugDescription)"
        } catch {
            self.error = "\(url.lastPathComponent): \(error.localizedDescription)"
        }
    }
}
