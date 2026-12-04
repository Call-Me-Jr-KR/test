import AVFoundation
import MediaPlayer
import UIKit

@MainActor
final class AudioSessionManager {
    static let shared = AudioSessionManager()

    var onPlay: (() -> Void)?
    var onPause: (() -> Void)?
    var onPlayPause: (() -> Void)?
    var onNext: (() -> Void)?
    var onPrevious: (() -> Void)?
    var onSeek: ((Double) -> Void)?
    var onInterruptionBegan: (() -> Void)?
    var onInterruptionEndedResume: (() -> Void)?
    var onRouteDisconnected: (() -> Void)?
    var onMediaServicesReset: (() -> Void)?

    private var remoteCommandsConfigured = false
    private var lastMixWithGames: Bool = false
    private var lastConfiguredMix: Bool? = nil
    private var isSessionActive: Bool = false
    private let hiddenVolumeView: MPVolumeView
    private var silentPlayer: AVAudioPlayer?
    private var cachedArtworkSource: UIImage? = nil
    private var cachedMPArtwork: MPMediaItemArtwork? = nil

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

            if type == .began {
                Task { @MainActor in
                    self?.stopBackgroundKeepAlive()
                    self?.isSessionActive = false
                    self?.onInterruptionBegan?()
                }
            } else if type == .ended {
                let optionsVal = info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                let options = AVAudioSession.InterruptionOptions(rawValue: optionsVal)
                if options.contains(.shouldResume) {
                    Task { @MainActor in
                        self?.ensureSessionActive(force: true)
                        self?.onInterruptionEndedResume?()
                    }
                }
            }
        }

        NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            guard let info = notification.userInfo,
                  let reasonVal = info[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: reasonVal) else { return }

            if reason == .oldDeviceUnavailable {
                Task { @MainActor in
                    self?.stopBackgroundKeepAlive()
                    self?.onRouteDisconnected?()
                }
            }
        }

        NotificationCenter.default.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.silentPlayer = nil
                self.isSessionActive = false
                self.lastConfiguredMix = nil
                self.resetRemoteCommands()
                self.configure(mixWithGames: self.lastMixWithGames, activate: true)
                self.onMediaServicesReset?()
            }
        }
    }

    func configure(mixWithGames: Bool, activate: Bool = true) {
        lastMixWithGames = mixWithGames
        let session = AVAudioSession.sharedInstance()
        let options: AVAudioSession.CategoryOptions = mixWithGames ? [.mixWithOthers] : []
        do {
            if lastConfiguredMix != mixWithGames {
                try session.setCategory(.playback, mode: .default, options: options)
                lastConfiguredMix = mixWithGames
            }
            if activate {
                try session.setActive(true)
                isSessionActive = true
            }
        } catch {
            isSessionActive = false
        }
        setupRemoteCommandsIfNeeded()
        if activate {
            enforceTrackButtonsOnRemoteCenter()
        }
    }

    func ensureSessionActive(force: Bool = false) {
        let session = AVAudioSession.sharedInstance()
        let options: AVAudioSession.CategoryOptions = lastMixWithGames ? [.mixWithOthers] : []
        do {
            if force || lastConfiguredMix != lastMixWithGames {
                try session.setCategory(.playback, mode: .default, options: options)
                lastConfiguredMix = lastMixWithGames
            }
            // Always activate to recover from silent iOS audio session deactivation
            try session.setActive(true)
            isSessionActive = true
        } catch {
            isSessionActive = false
        }
        setupRemoteCommandsIfNeeded()
        enforceTrackButtonsOnRemoteCenter()
    }

    /// Keeps iOS UIBackgroundModes(audio) active for WKWebView fallback playback
    /// and across brief track-end transitions (stopped automatically when paused or idle).
    func startBackgroundKeepAlive() {
        ensureSessionActive()
        if silentPlayer == nil {
            let wav = Self.makeSilentWavData()
            if let player = try? AVAudioPlayer(data: wav) {
                player.numberOfLoops = -1
                player.volume = 0.01
                player.prepareToPlay()
                silentPlayer = player
            }
        }
        if silentPlayer?.isPlaying == false {
            silentPlayer?.play()
        }
    }

    func stopBackgroundKeepAlive() {
        if silentPlayer?.isPlaying == true {
            silentPlayer?.stop()
        }
    }

    func updateNowPlaying(
        title: String,
        artist: String = "KONG_TUBE",
        isPlaying: Bool,
        duration: Double = 0,
        elapsed: Double = 0,
        playbackRate: Double = 1.0,
        isLive: Bool = false,
        artwork: UIImage? = nil,
        enforceRemoteButtons: Bool = false
    ) {
        let safeRate = (playbackRate.isFinite && playbackRate > 0) ? playbackRate : 1.0
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title.isEmpty ? "KONG_TUBE" : title,
            MPMediaItemPropertyArtist: artist.isEmpty ? "KONG_TUBE" : artist,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? safeRate : 0.0,
            MPNowPlayingInfoPropertyIsLiveStream: isLive
        ]
        if !isLive && duration > 0 && duration.isFinite {
            let safeElapsed = elapsed.isFinite ? max(0, min(duration, elapsed)) : 0
            info[MPMediaItemPropertyPlaybackDuration] = duration
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = safeElapsed
        }
        if let artwork {
            if cachedArtworkSource !== artwork {
                cachedArtworkSource = artwork
                cachedMPArtwork = MPMediaItemArtwork(boundsSize: artwork.size) { _ in artwork }
            }
            if let mpArt = cachedMPArtwork {
                info[MPMediaItemPropertyArtwork] = mpArt
            }
        } else {
            cachedArtworkSource = nil
            cachedMPArtwork = nil
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        if enforceRemoteButtons {
            enforceTrackButtonsOnRemoteCenter()
        }
    }

    /// Ensures Lock Screen & Control Center always show Previous / Next Track buttons
    /// instead of -10s / +10s skip buttons (even if WKWebView tries to enable skip commands).
    func enforceTrackButtonsOnRemoteCenter() {
        let center = MPRemoteCommandCenter.shared()
        center.skipForwardCommand.isEnabled = false
        center.skipBackwardCommand.isEnabled = false
        center.seekForwardCommand.isEnabled = false
        center.seekBackwardCommand.isEnabled = false
        center.nextTrackCommand.isEnabled = true
        center.previousTrackCommand.isEnabled = true
        center.playCommand.isEnabled = true
        center.pauseCommand.isEnabled = true
        center.togglePlayPauseCommand.isEnabled = true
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
        return max(0, min(100, Int((vol * 100.0).rounded())))
    }

    private func attachHiddenVolumeViewIfNeeded() {
        guard hiddenVolumeView.superview == nil else { return }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        if let window = scene?.windows.first(where: { $0.isKeyWindow }) ?? scene?.windows.first {
            window.addSubview(hiddenVolumeView)
        }
    }

    private func resetRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.removeTarget(nil)
        center.pauseCommand.removeTarget(nil)
        center.togglePlayPauseCommand.removeTarget(nil)
        center.nextTrackCommand.removeTarget(nil)
        center.previousTrackCommand.removeTarget(nil)
        center.changePlaybackPositionCommand.removeTarget(nil)
        remoteCommandsConfigured = false
    }

    private func setupRemoteCommandsIfNeeded() {
        guard !remoteCommandsConfigured else { return }
        remoteCommandsConfigured = true

        let center = MPRemoteCommandCenter.shared()

        // Explicitly disable -10s / +10s skip buttons so Lock Screen & Control Center show Prev / Next Track
        center.skipForwardCommand.isEnabled = false
        center.skipBackwardCommand.isEnabled = false
        center.seekForwardCommand.isEnabled = false
        center.seekBackwardCommand.isEnabled = false

        center.playCommand.isEnabled = true
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                if let play = self?.onPlay {
                    play()
                } else {
                    self?.onPlayPause?()
                }
            }
            return .success
        }

        center.pauseCommand.isEnabled = true
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                if let pause = self?.onPause {
                    pause()
                } else {
                    self?.onPlayPause?()
                }
            }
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

        center.changePlaybackPositionCommand.isEnabled = true
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let targetTime = posEvent.positionTime
            Task { @MainActor in self?.onSeek?(targetTime) }
            return .success
        }
    }

    /// Generates an in-memory 1-second 8kHz mono 16-bit PCM WAV buffer of pure digital silence.
    private static func makeSilentWavData() -> Data {
        let sampleRate: UInt32 = 8000
        let channels: UInt16 = 1
        let bitsPerSample: UInt16 = 16
        let numSamples: UInt32 = sampleRate
        let dataSize: UInt32 = numSamples * UInt32(channels) * UInt32(bitsPerSample / 8)
        let chunkSize: UInt32 = 36 + dataSize
        let byteRate: UInt32 = sampleRate * UInt32(channels) * UInt32(bitsPerSample / 8)
        let blockAlign: UInt16 = channels * (bitsPerSample / 8)

        var data = Data(capacity: Int(44 + dataSize))
        func appendLE<T: FixedWidthInteger>(_ value: T) {
            var le = value.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }

        data.append(contentsOf: [0x52, 0x49, 0x46, 0x46]) // "RIFF"
        appendLE(chunkSize)
        data.append(contentsOf: [0x57, 0x41, 0x56, 0x45]) // "WAVE"
        data.append(contentsOf: [0x66, 0x6D, 0x74, 0x20]) // "fmt "
        appendLE(UInt32(16))
        appendLE(UInt16(1)) // PCM
        appendLE(channels)
        appendLE(sampleRate)
        appendLE(byteRate)
        appendLE(blockAlign)
        appendLE(bitsPerSample)
        data.append(contentsOf: [0x64, 0x61, 0x74, 0x61]) // "data"
        appendLE(dataSize)
        data.append(Data(count: Int(dataSize)))
        return data
    }
}
