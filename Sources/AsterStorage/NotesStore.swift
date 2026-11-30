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

    private var watcher: FileWatcher?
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
        watcher = FileWatcher(url: url) { [weak self] in self?.reload() }
        watcher?.start()
    }

    public func stop() {
        watcher?.stop()
        watcher = nil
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
            lastError = nil
            log.info("Loaded \(new.items.count) notes")
            if old != new { onChange?(old, new) }
        } catch {
            lastError = "Couldn't read notes: \(error.localizedDescription)"
            log.error("\(self.lastError ?? "", privacy: .public)")
        }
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
