import Foundation

/// Coarse kinds of apps. Aster only ever looks at the frontmost app's bundle
/// identifier — never window titles or screen contents.
public enum AppKind: String, Codable, CaseIterable, Sendable {
    case xcode, vscode, androidStudio, jetbrains, aiEditor, otherEditor, terminal, simulator, apiTool
    case browser, chat, meeting, music, video, design, mail, finder, claude, notes, office, system, other

    public var isCoding: Bool {
        switch self {
        case .xcode, .vscode, .androidStudio, .jetbrains, .aiEditor, .otherEditor, .terminal, .simulator, .apiTool: true
        default: false
        }
    }

    public var isEditor: Bool {
        switch self {
        case .xcode, .vscode, .androidStudio, .jetbrains, .aiEditor, .otherEditor: true
        default: false
        }
    }
}

public struct AppInfo: Equatable, Sendable {
    public var bundleID: String
    public var name: String
    public var kind: AppKind

    public init(bundleID: String, name: String, kind: AppKind) {
        self.bundleID = bundleID
        self.name = name
        self.kind = kind
    }
}

public enum AppCatalog {
    /// Apps Aster has its own special reactions for.
    public enum Special: String, Sendable {
        case claude, antigravity
    }

    public static func special(_ bundleID: String) -> Special? {
        if bundleID == "com.anthropic.claudefordesktop" { return .claude }
        if bundleID.hasPrefix("com.google.antigravity") { return .antigravity }
        return nil
    }

    public static func kind(forBundleID id: String) -> AppKind {
        if let exact = table[id] { return exact }
        let lower = id.lowercased()
        for (prefix, kind) in prefixes where lower.hasPrefix(prefix) { return kind }
        return .other
    }

    static let table: [String: AppKind] = [
        "com.apple.dt.Xcode": .xcode,
        "com.apple.iphonesimulator": .simulator,
        "com.microsoft.VSCode": .vscode,
        "com.microsoft.VSCodeInsiders": .vscode,
        "com.vscodium": .vscode,
        "com.visualstudio.code.oss": .vscode,
        "com.google.android.studio": .androidStudio,
        "com.google.android.studio-EAP": .androidStudio,
        "com.todesktop.230313mzl4w4u92": .aiEditor, // Cursor
        "com.exafunction.windsurf": .aiEditor,
        "com.google.antigravity": .aiEditor,
        "com.google.antigravity-ide": .aiEditor,
        "com.trae.app": .aiEditor,
        "dev.zcode.app": .aiEditor,
        "ai.opencode.desktop": .aiEditor,
        "dev.zed.Zed": .otherEditor,
        "dev.zed.Zed-Preview": .otherEditor,
        "com.sublimetext.4": .otherEditor,
        "com.sublimetext.3": .otherEditor,
        "com.panic.Nova": .otherEditor,
        "com.barebones.bbedit": .otherEditor,
        "org.vim.MacVim": .otherEditor,
        "com.coteditor.CotEditor": .otherEditor,
        "com.apple.Terminal": .terminal,
        "com.googlecode.iterm2": .terminal,
        "dev.warp.Warp-Stable": .terminal,
        "dev.warp.Warp": .terminal,
        "com.mitchellh.ghostty": .terminal,
        "net.kovidgoyal.kitty": .terminal,
        "org.alacritty": .terminal,
        "io.alacritty": .terminal,
        "com.github.wez.wezterm": .terminal,
        "co.zeit.hyper": .terminal,
        "com.postmanlabs.mac": .apiTool,
        "com.usebruno.app": .apiTool,
        "com.insomnia.app": .apiTool,
        "com.apple.Safari": .browser,
        "com.apple.SafariTechnologyPreview": .browser,
        "com.google.Chrome": .browser,
        "com.google.Chrome.canary": .browser,
        "company.thebrowser.Browser": .browser,
        "com.brave.Browser": .browser,
        "com.microsoft.edgemac": .browser,
        "org.mozilla.firefox": .browser,
        "com.operasoftware.Opera": .browser,
        "com.vivaldi.Vivaldi": .browser,
        "app.zen-browser.zen": .browser,
        "com.kagi.kagimacOS": .browser,
        "com.tinyspeck.slackmacgap": .chat,
        "com.hnc.Discord": .chat,
        "com.apple.MobileSMS": .chat,
        "net.whatsapp.WhatsApp": .chat,
        "ru.keepcoder.Telegram": .chat,
        "com.microsoft.teams2": .chat,
        "com.microsoft.teams": .chat,
        "us.zoom.xos": .meeting,
        "com.apple.FaceTime": .meeting,
        "com.cisco.webexmeetingsapp": .meeting,
        "Cisco-Systems.Spark": .meeting,
        "com.loom.desktop": .meeting,
        "com.spotify.client": .music,
        "com.apple.Music": .music,
        "com.apple.podcasts": .music,
        "com.apple.TV": .video,
        "org.videolan.vlc": .video,
        "com.colliderli.iina": .video,
        "com.eltima.elmedia6.mas": .video,
        "com.figma.Desktop": .design,
        "com.bohemiancoding.sketch3": .design,
        "com.pixelmatorteam.pixelmator.x": .design,
        "com.apple.mail": .mail,
        "com.microsoft.Outlook": .mail,
        "com.readdle.smartemail-Mac": .mail,
        "com.apple.finder": .finder,
        "com.anthropic.claudefordesktop": .claude,
        "com.apple.Notes": .notes,
        "md.obsidian": .notes,
        "notion.id": .notes,
        "com.apple.reminders": .notes,
        "com.apple.iWork.Keynote": .office,
        "com.apple.iWork.Pages": .office,
        "com.apple.iWork.Numbers": .office,
        "com.microsoft.Word": .office,
        "com.microsoft.Excel": .office,
        "com.microsoft.Powerpoint": .office,
        "com.apple.systempreferences": .system,
        "com.apple.ActivityMonitor": .system,
    ]

    static let prefixes: [(String, AppKind)] = [
        ("com.jetbrains.", .jetbrains),
        ("com.google.android.studio", .androidStudio),
        ("com.adobe.", .design),
    ]
}

/// Websites Aster has opinions about (opt-in browser awareness only).
public enum SiteKind: String, Codable, Sendable {
    case youtube, video, social, stackOverflow, github, docs, claude, meeting, other
}

public enum SiteCatalog {
    public static func kind(forHost rawHost: String) -> SiteKind {
        var host = rawHost.lowercased()
        if host.hasPrefix("www.") { host.removeFirst(4) }
        if host.hasPrefix("m.") { host.removeFirst(2) }
        func matches(_ domains: [String]) -> Bool {
            domains.contains { host == $0 || host.hasSuffix("." + $0) }
        }
        if matches(["youtube.com", "youtu.be"]) { return .youtube }
        if matches(["netflix.com", "twitch.tv", "primevideo.com", "disneyplus.com", "hulu.com", "max.com"]) { return .video }
        if matches(["twitter.com", "x.com", "reddit.com", "instagram.com", "tiktok.com", "facebook.com",
                    "threads.net", "bsky.app", "9gag.com"]) { return .social }
        if matches(["stackoverflow.com", "stackexchange.com", "superuser.com", "serverfault.com"]) { return .stackOverflow }
        if matches(["github.com", "gitlab.com", "bitbucket.org"]) { return .github }
        if matches(["claude.ai", "anthropic.com"]) { return .claude }
        if matches(["meet.google.com", "zoom.us", "teams.microsoft.com"]) { return .meeting }
        if matches(["developer.apple.com", "docs.flutter.dev", "api.flutter.dev", "pub.dev", "developer.android.com",
                    "developer.mozilla.org", "docs.swift.org", "swift.org", "kotlinlang.org", "dart.dev",
                    "docs.python.org", "devdocs.io"]) { return .docs }
        return .other
    }
}
