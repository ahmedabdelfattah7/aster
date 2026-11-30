import Foundation

public enum MusicPlayer: String, Codable, Sendable {
    case spotify, appleMusic

    public var displayName: String {
        switch self {
        case .spotify: "Spotify"
        case .appleMusic: "Apple Music"
        }
    }
}

public struct NowPlaying: Equatable, Sendable {
    public var player: MusicPlayer
    public var isPlaying: Bool
    public var track: String?
    public var artist: String?

    public init(player: MusicPlayer, isPlaying: Bool, track: String? = nil, artist: String? = nil) {
        self.player = player
        self.isPlaying = isPlaying
        self.track = track
        self.artist = artist
    }

    /// Reads the userInfo that Spotify / Apple Music broadcast. Pure & tested.
    public static func parse(player: MusicPlayer, userInfo: [AnyHashable: Any]?) -> NowPlaying? {
        guard let info = userInfo, let state = info["Player State"] as? String else { return nil }
        func text(_ key: String) -> String? {
            guard let value = (info[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
            return value.count > 40 ? String(value.prefix(39)) + "…" : value
        }
        return NowPlaying(player: player, isPlaying: state == "Playing", track: text("Name"), artist: text("Artist"))
    }
}

/// Notices music via the playback broadcasts Spotify and Apple Music send
/// to every app (distributed notifications). No permissions, no AppleScript,
/// nothing stored. Only changes are visible — Aster can't ask what's
/// playing right now, so it learns on the next play/pause/track change.
public final class MusicMonitor {
    public var onEvent: ((AwarenessEvent) -> Void)?
    private var observers: [NSObjectProtocol] = []

    static let sources: [(String, MusicPlayer)] = [
        ("com.spotify.client.PlaybackStateChanged", .spotify),
        ("com.apple.Music.playerInfo", .appleMusic),
    ]

    public init() {}

    public var isRunning: Bool { !observers.isEmpty }

    public func start() {
        guard observers.isEmpty else { return }
        let center = DistributedNotificationCenter.default()
        for (name, player) in Self.sources {
            observers.append(center.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] note in
                guard let now = NowPlaying.parse(player: player, userInfo: note.userInfo) else { return }
                self?.onEvent?(.music(now))
            })
        }
    }

    public func stop() {
        observers.forEach { DistributedNotificationCenter.default().removeObserver($0) }
        observers.removeAll()
    }
}
