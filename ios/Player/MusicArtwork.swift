import MediaPlayer
import SwiftUI

enum MusicCommand: String { case previous, play, pause, next }

/// Control the Music app's current item without replacing its queue.
final class MusicTransport {
    private var observedPlayback = false
    private var observers: [NSObjectProtocol] = []
    private var controller: MPMusicPlayerController?
    private let update: (Bool?) -> Void

    init(update: @escaping (Bool?) -> Void) {
        self.update = update
    }

    func start() {
        guard MPMediaLibrary.authorizationStatus() == .authorized else { return }
        if controller == nil {
            let music = MPMusicPlayerController.systemMusicPlayer
            controller = music
            let events: [Notification.Name] = [.MPMusicPlayerControllerPlaybackStateDidChange]
            observers = events.map { name in
                NotificationCenter.default.addObserver(forName: name, object: music, queue: .main) { [weak self] _ in
                    self?.refresh()
                }
            }
            music.beginGeneratingPlaybackNotifications()
        }
        refresh()
    }

    func send(_ command: MusicCommand) {
        guard let music = controller, MPMediaLibrary.authorizationStatus() == .authorized,
              observedPlayback else { return }
        switch command {
        case .play where music.playbackState == .paused: music.play()
        case .pause where music.playbackState == .playing: music.pause()
        case .next: music.skipToNextItem()
        case .previous: music.skipToPreviousItem()
        default: break
        }
        refresh()
    }

    func stop() {
        observedPlayback = false
        for token in observers { NotificationCenter.default.removeObserver(token) }
        observers.removeAll()
        controller?.endGeneratingPlaybackNotifications()
        controller = nil
    }

    deinit { stop() }

    private func refresh() {
        guard let music = controller, MPMediaLibrary.authorizationStatus() == .authorized else {
            observedPlayback = false
            update(nil)
            return
        }
        switch music.playbackState {
        case .playing:
            observedPlayback = true
            update(true)
        case .paused where observedPlayback:
            update(false)
        default:
            observedPlayback = false
            update(nil)
        }
    }
}
