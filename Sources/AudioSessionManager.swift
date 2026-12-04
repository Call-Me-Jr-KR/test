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
    var onInterruptionEndedResume: (() -> Void)?

    private var remoteCommandsConfigured = false
    private var lastMixWithGames: Bool = true
    private let hiddenVolumeView: MPVolumeView
    private var silentPlayer: AVAudioPlayer?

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
                        self?.ensureSessionActive()
                        self?.onInterruptionEndedResume?()
                    }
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
                self.configure(mixWithGames: self.lastMixWithGames)
            }
        }
    }

    func configure(mixWithGames: Bool) {
        lastMixWithGames = mixWithGames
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

    func ensureSessionActive() {
        let session = AVAudioSession.sharedInstance()
        let options: AVAudioSession.CategoryOptions = lastMixWithGames ? [.mixWithOthers] : []
        do {
            try session.setCategory(.playback, mode: .default, options: options)
            try session.setActive(true)
        } catch {
            // Best effort
        }
        enforceTrackButtonsOnRemoteCenter()
    }

    /// Keeps iOS UIBackgroundModes(audio) active so WKWebView WebContent is never suspended
    /// when locking the screen, switching apps, or transitioning between tracks (even with .mixWithOthers).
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
        silentPlayer?.stop()
    }

    func updateNowPlaying(
        title: String,
        artist: String = "KONG_TUBE",
        isPlaying: Bool,
        duration: Double = 0,
        elapsed: Double = 0,
        artwork: UIImage? = nil
    ) {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title.isEmpty ? "KONG_TUBE" : title,
            MPMediaItemPropertyArtist: artist.isEmpty ? "KONG_TUBE" : artist,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        if duration > 0 && duration.isFinite {
            info[MPMediaItemPropertyPlaybackDuration] = duration
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = max(0, min(duration, elapsed))
        }
        if let artwork {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: artwork.size) { _ in artwork }
        } else if let existingArt = MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPMediaItemPropertyArtwork] {
            info[MPMediaItemPropertyArtwork] = existingArt
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        enforceTrackButtonsOnRemoteCenter()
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
