import AVFoundation
import Combine
import Foundation
import SovEmuKit

/// Background music for the menus, as the Android app's and the web client's: the server's tracks
/// (`menuMusic`, signed `/media/music/…` URLs; the app ships none), shuffled, one after another
/// (reshuffled after the last), and none again until at least two others have played: across a
/// reshuffle too, and across launches, since the device remembers the last two (`MenuShuffle`).
/// It fades in and out. Streamed with AVPlayer. It plays in the ambient category, so the silent
/// switch mutes it and it mixes with what else is playing; a game has its own sound, so it stops
/// for one.
/// The list is read again before the music starts once it is an hour old (`MenuTracks`), so a
/// signed URL is never used past its expiry. Each track that starts is told to `onTrack`, for the
/// now-playing toast; one playing again after a fade out is not.
@MainActor
final class MenuMusic {
    private static let fade: Duration = .milliseconds(600)
    private static let fadeSteps = 20

    /// How loud it plays, the player's choice (`AppSettings.musicVolume`): heard at once while a
    /// track plays, and what each fade in rises to.
    var volume: Float = MusicVolume.default {
        didSet {
            guard volume != oldValue, wanted, let player else { return }
            fading?.cancel()
            player.volume = volume
        }
    }

    /// The signed-in server's API; music waits for one. Another (a sign-in, another server):
    /// its own tracks, read afresh.
    var api: SovEmuAPI? {
        didSet {
            guard api !== oldValue else { return }
            list.forget()
            stopTrack()
            if wanted { resume() }
        }
    }

    private var list = MenuTracks()
    private var order: [String] = []
    private static let recentKey = "menuMusicRecent"
    /// The tracks played last, oldest first, kept on the device for the next launch.
    private var recent: [String] = UserDefaults.standard.stringArray(forKey: MenuMusic.recentKey) ?? [] {
        didSet { UserDefaults.standard.set(recent, forKey: Self.recentKey) }
    }
    private var next = 0
    private var player: AVPlayer?
    private var playing: String?
    private var wanted = false
    private var fading: Task<Void, Never>?
    private var reading: Task<Void, Never>?
    private var ended: Task<Void, Never>?
    /// Tracks that failed in a row: once every one has, the list is read again.
    private var failures = 0
    /// Told each time a track starts.
    var onTrack: ((MenuTrack) -> Void)?
    /// The track loaded last has not been told to `onTrack` yet: it is, when it first plays.
    private var unannounced: MenuTrack?

    /// Whether the menus want music now: fades in or out to match.
    func play(_ on: Bool) {
        guard on != wanted else { return }
        wanted = on
        if on {
            resume()
        } else {
            fadeTo(0, pause: true)
        }
    }

    /// Plays, reading the server's list first when it is stale.
    private func resume() {
        guard list.stale else { return start() }
        guard let api, reading == nil else { return }
        reading = Task {
            defer { reading = nil }
            // Signed out, or the server unreachable: no music, and the next resume asks again.
            guard let fresh = try? await api.menuMusic() else { return }
            if !list.update(fresh) {
                // Other tracks: a new order (shuffled as the first track loads), from its start.
                // The same ones keep their place, and the next track starts from its renewed URL.
                order = fresh.map(\.id)
                next = 0
                stopTrack()
            }
            failures = 0
            if wanted { start() }
        }
    }

    private func start() {
        // A game's WebRTC audio session may have changed the category: put it back first.
        try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        if player == nil { startNext() }
        guard let player else { return }
        player.play()
        announce()
        fadeTo(volume)
    }

    /// Tells `onTrack` of the track just loaded, the first time it plays.
    private func announce() {
        guard let track = unannounced else { return }
        unannounced = nil
        recent = MenuShuffle.played(track.id, after: recent)
        onTrack?(track)
    }

    /// Loads the next track in the order (a new order after the last) and watches for its end.
    private func startNext() {
        guard !order.isEmpty else { return }
        if next == 0 { order = MenuShuffle.spaced(order, after: recent) }
        let id = order[next]
        next = (next + 1) % order.count
        guard let track = list.tracks.first(where: { $0.id == id }) else { return }
        unannounced = track
        let item = AVPlayerItem(url: track.url)
        let player = AVPlayer(playerItem: item)
        player.volume = 0
        self.player = player
        playing = id
        ended?.cancel()
        ended = Task { [weak self] in
            await withTaskGroup(of: Bool.self) { group in
                group.addTask {
                    for await _ in NotificationCenter.default.notifications(
                        named: AVPlayerItem.didPlayToEndTimeNotification, object: item) { return true }
                    return true
                }
                group.addTask {
                    for await _ in NotificationCenter.default.notifications(
                        named: AVPlayerItem.failedToPlayToEndTimeNotification, object: item) { return false }
                    return false
                }
                // A track that cannot load fails its item rather than posting either.
                group.addTask { @MainActor in
                    for await status in item.publisher(for: \.status).values where status == .failed { return false }
                    return false
                }
                let finished = await group.next() ?? false
                group.cancelAll()
                await self?.trackEnded(playedThrough: finished)
            }
        }
    }

    /// At a track's end: the next one. A track that could not play (removed from the server, its
    /// URL expired) is skipped, until every track has failed in a row; then the list is read again.
    private func trackEnded(playedThrough: Bool) {
        failures = playedThrough ? 0 : failures + 1
        let volume = player?.volume ?? self.volume
        stopTrack()
        if failures >= order.count {
            list.forget()
            failures = 0
            if wanted { resume() }
            return
        }
        startNext()
        guard wanted, let player else { return }
        player.volume = volume
        player.play()
        announce()
    }

    private func stopTrack() {
        ended?.cancel()
        player?.pause()
        player = nil
        playing = nil
    }

    /// Ramps the volume to `target` over `fade`; at silence, pauses (keeping its place) if `pause`.
    private func fadeTo(_ target: Float, pause: Bool = false) {
        fading?.cancel()
        guard let player else { return }
        let from = player.volume
        fading = Task {
            for step in 1...Self.fadeSteps {
                try? await Task.sleep(for: Self.fade / Self.fadeSteps)
                // Cancelled by a newer fade, which takes over from wherever this one got to.
                if Task.isCancelled { return }
                player.volume = from + (target - from) * Float(step) / Float(Self.fadeSteps)
            }
            if pause && target == 0 && !wanted { player.pause() }
        }
    }
}
