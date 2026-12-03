import AppKit
import MediaPlayer

/// Publishes the current track to Control Center's Now Playing and handles media keys (F7/F8/F9).
@MainActor
final class NowPlaying {
    private let player: Player
    private var artwork: MPMediaItemArtwork?
    private var artworkFor: URL?
    private var lastPush = Date.distantPast

    init(player: Player) {
        self.player = player
        let c = MPRemoteCommandCenter.shared()
        // Play/pause go to an explicit state, so a second handler (e.g. WebKit's own) can't cancel it out.
        c.togglePlayPauseCommand.addTarget { [weak self] _ in self?.run { p in p.isPlaying ? p.pause() : p.play() } ?? .success }
        c.playCommand.addTarget { [weak self] _ in self?.run { $0.play() } ?? .success }
        c.pauseCommand.addTarget { [weak self] _ in self?.run { $0.pause() } ?? .success }
        c.nextTrackCommand.addTarget { [weak self] _ in self?.run { $0.next() } ?? .success }
        c.previousTrackCommand.addTarget { [weak self] _ in self?.run { $0.previous() } ?? .success }
        c.changePlaybackPositionCommand.addTarget { [weak self] e in
            guard let e = e as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            return self?.run { $0.seek(to: e.positionTime) } ?? .success
        }
    }

    private nonisolated func run(_ action: @escaping @MainActor (Player) -> Void) -> MPRemoteCommandHandlerStatus {
        MainActor.assumeIsolated {
            action(player)
            update(force: true)
        }
        return .success
    }

    /// Called every poll; only pushes to the system when something changed or every few seconds.
    func update(force: Bool = false) {
        guard force || Date().timeIntervalSince(lastPush) > 3 else { return }
        lastPush = Date()
        let center = MPNowPlayingInfoCenter.default()
        guard player.hasMedia else {
            center.nowPlayingInfo = nil
            center.playbackState = .stopped
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: player.title,
            MPMediaItemPropertyArtist: player.artist,
            MPMediaItemPropertyPlaybackDuration: player.duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: player.currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: player.isPlaying ? 1.0 : 0.0,
        ]
        if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
        center.nowPlayingInfo = info
        center.playbackState = player.isPlaying ? .playing : .paused
        loadArtworkIfNeeded()
    }

    private func loadArtworkIfNeeded() {
        guard let url = player.artworkURL, url != artworkFor else { return }
        artworkFor = url
        artwork = nil
        Task {
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let img = NSImage(data: data), url == self.artworkFor else { return }
            self.artwork = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
            self.update(force: true)
        }
    }
}
