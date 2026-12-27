import AVKit
import SwiftUI

/// Plays a film or a sound with the player of the system. It starts when the person says so.
///
/// The player shows its controls only after a tap, so there is a button on it before the start.
struct MediaPage: View {
    @State private var playback = Playback()
    let file: URL
    let title: String
    let drawn: () -> Void
    let refused: () -> Void

    var body: some View {
        PlayerScreen(playback: playback, file: file, title: title, drawn: drawn, refused: refused)
            .overlay {
                if playback.isWaiting {
                    Button(action: playback.start) {
                        // The system has a name for this symbol in each language.
                        Image(systemName: "play.fill").font(.system(size: 34)).frame(width: 76, height: 76)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.white)
                    .glassEffect(.viewer.interactive(), in: .circle)
                    .accessibilityAddTraits(.startsMediaSession)
                    .accessibilityIdentifier("play")
                }
            }
    }
}

private struct PlayerScreen: UIViewControllerRepresentable {
    let playback: Playback
    let file: URL
    let title: String
    let drawn: () -> Void
    let refused: () -> Void

    func makeCoordinator() -> Playback { playback }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let screen = AVPlayerViewController()
        screen.allowsPictureInPicturePlayback = false
        screen.view.backgroundColor = .clear
        screen.view.accessibilityIdentifier = "media"
        screen.view.accessibilityLabel = title
        playback.show(file, on: screen, drawn: drawn, refused: refused)
        return screen
    }

    func updateUIViewController(_ screen: AVPlayerViewController, context: Context) {}

    static func dismantleUIViewController(_ screen: AVPlayerViewController, coordinator: Playback) {
        coordinator.stop()
    }
}

/// Follows a film or a sound: when there is something to see or to hear, when it starts, and when it is damaged.
@Observable
final class Playback {
    /// It is ready and stands at its beginning.
    private(set) var isWaiting = false
    @ObservationIgnored private var screen: AVPlayerViewController?
    @ObservationIgnored private var watches: [NSKeyValueObservation] = []
    @ObservationIgnored private var drawn: () -> Void = {}
    @ObservationIgnored private var refused: () -> Void = {}

    func show(
        _ file: URL, on screen: AVPlayerViewController, drawn: @escaping () -> Void, refused: @escaping () -> Void
    ) {
        let item = AVPlayerItem(url: file)
        let player = AVPlayer(playerItem: item)
        screen.player = player
        (self.screen, self.drawn, self.refused) = (screen, drawn, refused)
        watches = [
            item.observe(\.status, options: .initial) { [weak self] _, _ in Task { @MainActor in self?.look() } },
            // A film is ready to play before it has a picture.
            screen.observe(\.isReadyForDisplay) { [weak self] _, _ in Task { @MainActor in self?.look() } },
            player.observe(\.timeControlStatus) { [weak self] _, _ in Task { @MainActor in self?.look() } }
        ]
    }

    private func look() {
        guard let screen, let player = screen.player, let item = player.currentItem else { return }
        switch item.status {
        case .failed: refused()
        case .readyToPlay where screen.isReadyForDisplay || !item.hasPicture:
            isWaiting = player.timeControlStatus == .paused && player.currentTime() == .zero
            drawn()
        default: break
        }
    }

    func start() {
        // The person has asked for the sound, so the switch for silence does not count.
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        screen?.player?.play()
    }

    func stop() {
        (watches, isWaiting) = ([], false)
        screen?.player?.pause()
        screen?.player = nil
        screen = nil
        // The music that the film has interrupted goes on.
        Task.detached { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
    }
}

extension AVPlayerItem {
    fileprivate var hasPicture: Bool { tracks.contains { $0.assetTrack?.mediaType == .video } }
}
