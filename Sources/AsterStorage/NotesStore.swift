import Foundation
import os

/// Owns the notes file: creates it on first run, parses it, and reloads it
/// whenever it changes on disk (no restart needed). Main-thread only.
public final class NotesStore {
    public private(set) var url: URL
    public private(set) var document = NotesDocument.empty
    public private(set) var lastLoaded: Date?
    public private(set) var lastError: String?

    /// Called after every successful reload with (old, new).
    public var onChange: ((NotesDocument, NotesDocument) -> Void)?

    private var source: DispatchSourceFileSystemObject?
    private var pollTimer: Timer?
    private var lastModified: Date?
    private var pendingReload: DispatchWorkItem?
    private let log = Logger(subsystem: "dev.aster.companion", category: "notes")

    public init(url: URL) {
        self.url = url
    }

    public static var defaultDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Aster", isDirectory: true)
    }

    public static var defaultURL: URL {
        defaultDirectory.appendingPathComponent("notes.md")
    }

    /// Creates the file from the template if it doesn't exist, loads it and
    /// starts watching it.
    public func start() {
        ensureExists()
        reload()
        watch()
        // Safety net for editors / sync tools that confuse kqueue.
        pollTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            self?.reloadIfModified()
        }
        pollTimer?.tolerance = 5
    }

    public func stop() {
        source?.cancel()
        source = nil
        pollTimer?.invalidate()
        pollTimer = nil
    }

    public func move(to newURL: URL) {
        stop()
        url = newURL
        start()
    }

    public func ensureExists() {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: url.path) else { return }
        do {
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try DefaultNotes.template.write(to: url, atomically: true, encoding: .utf8)
            log.info("Created notes file at \(self.url.path, privacy: .public)")
        } catch {
            lastError = "Couldn't create notes file: \(error.localizedDescription)"
        }
    }

    public func reload() {
        do {
            let text = try String(contentsOf: url, encoding: .utf8)
            let old = document
            let new = NotesParser.parse(text)
            document = new
            lastLoaded = Date()
            lastModified = modificationDate()
            lastError = nil
            log.info("Loaded \(new.items.count) notes")
            if old != new { onChange?(old, new) }
        } catch {
            lastError = "Couldn't read notes: \(error.localizedDescription)"
            log.error("\(self.lastError ?? "", privacy: .public)")
        }
    }

    private func reloadIfModified() {
        let mod = modificationDate()
        if mod != lastModified {
            if source == nil { watch() }
            reload()
        }
    }

    private func modificationDate() -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    private func scheduleReload() {
        pendingReload?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.reload() }
        pendingReload = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }

    /// kqueue watch. Editors often save by writing a new file and renaming it
    /// over the old one, which kills the watch — so on delete/rename we
    /// re-attach to the new file.
    private func watch(attempt: Int = 0) {
        source?.cancel()
        source = nil
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else {
            if attempt < 10 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.watch(attempt: attempt + 1) }
            }
            return
        }
        let src = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd, eventMask: [.write, .extend, .delete, .rename, .attrib], queue: .main
        )
        src.setEventHandler { [weak self, weak src] in
            guard let self, let src else { return }
            let flags = src.data
            if flags.contains(.delete) || flags.contains(.rename) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                    self?.watch()
                    self?.scheduleReload()
                }
            } else {
                self.scheduleReload()
            }
        }
        src.setCancelHandler { close(fd) }
        src.resume()
        source = src
    }
}

public enum DefaultNotes {
    public static let template = """
    # My Notes
    <!--
      This is Aster's notes file. Edit it whenever you like — Aster reloads it
      automatically, no restart needed.

      • Every "- item" under a heading is something Aster can say.
      • The heading decides the category:
          Notes / Reminders / Todo  → reminders (shown on the reminder interval)
          Funny / Jokes / Sentences → funny
          Motivational / Quotes     → motivational
          anything else             → custom (said at random)
          React: <situation>        → extra lines for a situation, e.g. "# React: xcode"
        Force a category with a tag:  "# Friday stuff [funny]"
      • Schedules:  "- Drink water @every 30m"   "- Stand-up @at 9:45"
      • Checkboxes: "- [ ] Ship it" — check it ("- [x]") and Aster celebrates.
    -->

    - Remember to take a break.
    - Don't forget to review the pull request.
    - Drink some water. @every 60m
    - [ ] Finish today's Flutter task.

    # Funny Sentences

    - Bro, you've been debugging for 3 hours.
    - Even the compiler needs a break.
    - That's a lot of semicolons.
    - Are we shipping this or what?
    - It works on my machine. Ship the machine.
    - I'm not saying it's a cache issue, but it's a cache issue.

    # Motivational

    - Small progress is still progress.
    - Keep building.
    - Done is better than perfect.
    - Future you will thank you for that test.

    # React: xcode

    - Xcode again? We should get a room.

    # React: tests-passed

    - Green across the board. Treat yourself.
    """
}
