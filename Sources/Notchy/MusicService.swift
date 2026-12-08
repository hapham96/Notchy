import AppKit

struct NowPlaying: Equatable {
    var title: String
    var artist: String
    var album: String
    var app: String          // "Spotify" | "Music"
    var isPlaying: Bool
    var position: Double     // seconds, at fetchedAt
    var duration: Double     // seconds
    var artworkURL: String
    var fetchedAt: Date

    func currentPosition(at date: Date) -> Double {
        guard isPlaying else { return position }
        return min(duration, position + date.timeIntervalSince(fetchedAt))
    }
}

/// Reads Spotify / Apple Music via AppleScript. Event-driven: refreshes on the
/// players' distributed notifications, never launches a player that isn't running.
@MainActor
final class MusicService: ObservableObject {
    @Published private(set) var now: NowPlaying?
    @Published private(set) var artwork: NSImage?
    @Published private(set) var permissionDenied = false

    private let queue = DispatchQueue(label: "notchy.music")
    private var artKey = ""

    private static let players: [(app: String, bundle: String)] = [
        ("Spotify", "com.spotify.client"),
        ("Music", "com.apple.Music"),
    ]

    init() {
        let dnc = DistributedNotificationCenter.default()
        for name in ["com.spotify.client.PlaybackStateChanged", "com.apple.Music.playerInfo"] {
            dnc.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in Task { @MainActor in self?.refresh() } }
        refresh()
    }

    func refresh() {
        let running = Self.players.filter {
            !NSRunningApplication.runningApplications(withBundleIdentifier: $0.bundle).isEmpty
        }
        guard !running.isEmpty else { now = nil; artwork = nil; return }
        queue.async {
            var best: NowPlaying?
            var denied = false
            for p in running {
                let (np, err) = Self.query(p.app)
                if err == -1743 { denied = true }
                guard let np else { continue }
                if np.isPlaying { best = np; break }
                if best == nil { best = np }
            }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.permissionDenied = denied && best == nil
                self.now = best
                self.loadArtwork(for: best)
            }
        }
    }

    /// For offscreen previews only.
    func setPreview(_ np: NowPlaying, artwork img: NSImage?) { now = np; artwork = img; artKey = "preview" }

    func playPause() { send("playpause") }
    func next() { send("next track") }
    func previous() { send("previous track") }

    private func send(_ command: String) {
        guard let app = now?.app else { return }
        queue.async {
            _ = Self.run("tell application \"\(app)\" to \(command)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in self?.refresh() }
        }
    }

    // MARK: - AppleScript

    nonisolated private static func query(_ app: String) -> (NowPlaying?, Int) {
        let artExpr = app == "Spotify" ? "artwork url of t" : "\"\""
        let src = """
        tell application "\(app)"
            if player state is stopped then return {"", "", "", "", "stopped", 0, 0}
            set t to current track
            return {name of t, artist of t, album of t, \(artExpr), (player state as string), player position, duration of t}
        end tell
        """
        let (desc, err) = run(src)
        guard let desc, desc.numberOfItems >= 7 else { return (nil, err) }
        func s(_ i: Int) -> String { desc.atIndex(i)?.stringValue ?? "" }
        func d(_ i: Int) -> Double { desc.atIndex(i)?.doubleValue ?? 0 }
        let state = s(5)
        if state == "stopped" || s(1).isEmpty { return (nil, 0) }
        var duration = d(7)
        if app == "Spotify" { duration /= 1000 }  // Spotify reports ms
        return (NowPlaying(title: s(1), artist: s(2), album: s(3), app: app,
                           isPlaying: state == "playing", position: d(6), duration: duration,
                           artworkURL: s(4), fetchedAt: Date()), 0)
    }

    nonisolated private static func run(_ source: String) -> (NSAppleEventDescriptor?, Int) {
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        let code = (error?[NSAppleScript.errorNumber] as? Int) ?? 0
        return (error == nil ? result : nil, code)
    }

    private func loadArtwork(for np: NowPlaying?) {
        guard let np else { artKey = ""; artwork = nil; return }
        let key = np.app + np.title + np.album
        guard key != artKey else { return }
        artKey = key
        if np.app == "Spotify", let url = URL(string: np.artworkURL), !np.artworkURL.isEmpty {
            URLSession.shared.dataTask(with: url) { data, _, _ in
                let img = data.flatMap { NSImage(data: $0) }
                DispatchQueue.main.async { [weak self] in
                    if self?.artKey == key { self?.artwork = img }
                }
            }.resume()
        } else if np.app == "Music" {
            queue.async {
                let (desc, _) = Self.run("""
                tell application "Music"
                    try
                        return raw data of artwork 1 of current track
                    end try
                end tell
                """)
                let img = desc.flatMap { NSImage(data: $0.data) }
                DispatchQueue.main.async { [weak self] in
                    if self?.artKey == key { self?.artwork = img }
                }
            }
        } else {
            artwork = nil
        }
    }
}
