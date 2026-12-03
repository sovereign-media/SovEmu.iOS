// A game's video snap in its panel, as SovEmu.Android's and SovEmu.Web's game panels play it.
import AVFoundation
import SovEmuKit
import SwiftUI
import UIKit

/// A game's video snap, muted and looping, as the game panel plays it on the other clients: it
/// starts after a moment (moving on quickly loads none) and fades in over the artwork once it can
/// play, so the artwork shows until then (and stays, if there is no video or it fails).
struct VideoSnap: View {
    @Environment(AppModel.self) private var model
    let path: String?
    @State private var player = AVQueuePlayer()
    @State private var looper: AVPlayerLooper?
    @State private var playing = false

    var body: some View {
        PlayerLayerView(player: player)
            .opacity(playing ? 1 : 0)
            .animation(.easeIn(duration: 0.4), value: playing)
            .allowsHitTesting(false)
            .task(id: path) {
                playing = false
                player.removeAllItems()
                looper = nil
                guard let url = model.api?.media(path) else { return }
                try? await Task.sleep(for: .milliseconds(900))
                guard !Task.isCancelled else { return }
                player.isMuted = true
                let item = AVPlayerItem(url: url)
                looper = AVPlayerLooper(player: player, templateItem: item)
                player.play()
                while !Task.isCancelled, player.currentItem?.status != .readyToPlay {
                    if player.currentItem?.status == .failed { return }
                    try? await Task.sleep(for: .milliseconds(100))
                }
                playing = !Task.isCancelled
            }
            .onDisappear {
                player.pause()
                player.removeAllItems()
            }
    }
}

/// An `AVPlayerLayer` in SwiftUI, filling its frame.
private struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer

    final class LayerView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        // `layerClass` above makes the layer an `AVPlayerLayer`.
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    func makeUIView(context: Context) -> LayerView {
        let view = LayerView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspectFill
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ view: LayerView, context: Context) {}
}
