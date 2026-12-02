import AVFoundation
import MediaPlayer
import UIKit

@MainActor
final class AudioSessionManager {
    static let shared = AudioSessionManager()

    var onPlayPause: (() -> Void)?
    var onNext: (() -> Void)?
    var onPrevious: (() -> Void)?
    var onInterruptionEndedResume: (() -> Void)?

    private var remoteCommandsConfigured = false
    private let hiddenVolumeView: MPVolumeView

    private init() {
        let view = MPVolumeView(frame: CGRect(x: -1000, y: -1000, width: 1, height: 1))
        view.isHidden = false
        view.alpha = 0.01
        self.hiddenVolumeView = view

        NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            guard let info = notification.userInfo,
                  let typeVal = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: typeVal) else { return }

            if type == .ended {
                let optionsVal = info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                let options = AVAudioSession.InterruptionOptions(rawValue: optionsVal)
                if options.contains(.shouldResume) {
                    Task { @MainActor in
                        self?.onInterruptionEndedResume?()
                    }
                }
            }
        }
    }

    func configure(mixWithGames: Bool) {
        let session = AVAudioSession.sharedInstance()
        // .playback supports Bluetooth A2DP & AirPlay natively; .mixWithOthers lets music play alongside mobile games
        let options: AVAudioSession.CategoryOptions = mixWithGames ? [.mixWithOthers] : []
        do {
            try session.setCategory(.playback, mode: .default, options: options)
            try session.setActive(true)
        } catch {
            // Best effort on simulator / restricted audio route
        }
        setupRemoteCommandsIfNeeded()
    }

    func updateNowPlaying(title: String, isPlaying: Bool) {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title.isEmpty ? "KONG_TUBE" : title,
            MPMediaItemPropertyArtist: "KONG_TUBE Music Browser",
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        if let existing = MPNowPlayingInfoCenter.default().nowPlayingInfo {
            for (k, v) in existing where info[k] == nil {
                info[k] = v
            }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    /// Sets iOS output volume at exact 1% resolution using Apple's public MPVolumeView slider.
    func setFineSystemVolume(percent: Int) {
        attachHiddenVolumeViewIfNeeded()
        let target = Float(max(0, min(100, percent))) / 100.0
        if let slider = hiddenVolumeView.subviews.first(where: { $0 is UISlider }) as? UISlider {
            DispatchQueue.main.async {
                slider.value = target
            }
        }
    }

    func currentSystemVolumePercent() -> Int {
        let vol = AVAudioSession.sharedInstance().outputVolume
        return Int((vol * 100.0).rounded())
    }

    private func attachHiddenVolumeViewIfNeeded() {
        guard hiddenVolumeView.superview == nil else { return }
        if let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
           let window = scene.windows.first(where: { $0.isKeyWindow }) ?? scene.windows.first {
            window.addSubview(hiddenVolumeView)
        }
    }

    private func setupRemoteCommandsIfNeeded() {
        guard !remoteCommandsConfigured else { return }
        remoteCommandsConfigured = true

        let center = MPRemoteCommandCenter.shared()

        center.playCommand.isEnabled = true
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.onPlayPause?() }
            return .success
        }

        center.pauseCommand.isEnabled = true
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.onPlayPause?() }
            return .success
        }

        center.togglePlayPauseCommand.isEnabled = true
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.onPlayPause?() }
            return .success
        }

        center.nextTrackCommand.isEnabled = true
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.onNext?() }
            return .success
        }

        center.previousTrackCommand.isEnabled = true
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.onPrevious?() }
            return .success
        }
    }
}
