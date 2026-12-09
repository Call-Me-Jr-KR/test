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
    var onToggleShuffle: ((Bool) -> Void)?
    var onToggleRepeat: ((Bool) -> Void)?
    var onChangePlaybackRate: ((Double) -> Void)?
    var onToggleLike: (() -> Void)?
    var onInterruptionBegan: (() -> Void)?
    var onInterruptionEndedResume: (() -> Void)?
    var onRouteDisconnected: (() -> Void)?
    var onRouteConnected: ((Bool) -> Void)?
    var onMediaServicesReset: (() -> Void)?

    private var remoteCommandsConfigured = false
    private var lastMixWithGames: Bool = false
    private var lastConfiguredMix: Bool? = nil
    private var isSessionActive: Bool = false
    private(set) var isCarPlayAudioConnected: Bool = false
    private let hiddenVolumeView: MPVolumeView
    private var silentPlayer: AVAudioPlayer?
    private var remoteCmdBgTaskId: UIBackgroundTaskIdentifier = .invalid
    private var cachedArtworkSource: UIImage? = nil
    private var cachedMPArtwork: MPMediaItemArtwork? = nil

    private init() {
        let view = MPVolumeView(frame: CGRect(x: -1000, y: -1000, width: 1, height: 1))
        view.isHidden = false
        view.alpha = 0.01
        self.hiddenVolumeView = view
        self.isCarPlayAudioConnected = Self.detectCarPlayAudioRoute()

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

            let prevRoute = info[AVAudioSessionRouteChangePreviousRouteKey] as? AVAudioSessionRouteDescription
            let disconnectedExternalOutput: Bool = {
                guard let prevOutputs = prevRoute?.outputs, !prevOutputs.isEmpty else { return true }
                let externalPorts: Set<AVAudioSession.Port> = [
                    .headphones, .bluetoothA2DP, .bluetoothHFP, .bluetoothLE,
                    .carAudio, .usbAudio, .lineOut, .airPlay
                ]
                return prevOutputs.contains { externalPorts.contains($0.portType) }
            }()

            Task { @MainActor in
                guard let self else { return }
                let carConnected = Self.detectCarPlayAudioRoute()
                self.isCarPlayAudioConnected = carConnected

                if reason == .oldDeviceUnavailable && disconnectedExternalOutput {
                    self.stopBackgroundKeepAlive()
                    self.onRouteDisconnected?()
                } else if reason == .newDeviceAvailable || carConnected {
                    self.onRouteConnected?(carConnected)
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

    static func detectCarPlayAudioRoute() -> Bool {
        AVAudioSession.sharedInstance().currentRoute.outputs.contains { $0.portType == .carAudio }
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

    /// Keeps iOS UIBackgroundModes(audio) active in background, during WKWebView fallback,
    /// and across track-end transitions (stopped automatically when paused or idle in foreground).
    func startBackgroundKeepAlive() {
        ensureSessionActive()
        if silentPlayer == nil {
            silentPlayer = Self.buildSilentPlayer()
        }
        if let player = silentPlayer {
            if !player.isPlaying {
                if !player.play() {
                    // Rebuild if iOS invalidated the audio unit after interruption/background transition
                    silentPlayer = Self.buildSilentPlayer()
                    silentPlayer?.play()
                }
            }
        }
    }

    private static func buildSilentPlayer() -> AVAudioPlayer? {
        let wav = makeSilentWavData()
        guard let player = try? AVAudioPlayer(data: wav) else { return nil }
        player.numberOfLoops = -1
        player.volume = 0.01
        player.prepareToPlay()
        return player
    }

    /// Synchronously claims a UIBackgroundTask + keeps audio session hot the instant a Lock Screen /
    /// CarPlay remote command arrives, so iOS cannot re-suspend the process before async Swift tasks run.
    func beginRemoteCommandKeepAlive() {
        startBackgroundKeepAlive()
        endRemoteCommandBgTask()
        remoteCmdBgTaskId = UIApplication.shared.beginBackgroundTask(withName: "KONG_TUBE_REMOTE_CMD") { [weak self] in
            Task { @MainActor in
                self?.endRemoteCommandBgTask()
            }
        }
        let captured = remoteCmdBgTaskId
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 12_000_000_000)
            guard let self, self.remoteCmdBgTaskId == captured else { return }
            self.endRemoteCommandBgTask()
        }
    }

    private func endRemoteCommandBgTask() {
        if remoteCmdBgTaskId != .invalid {
            UIApplication.shared.endBackgroundTask(remoteCmdBgTaskId)
            remoteCmdBgTaskId = .invalid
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
        albumTitle: String? = nil,
        isPlaying: Bool,
        duration: Double = 0,
        elapsed: Double = 0,
        playbackRate: Double = 1.0,
        isLive: Bool = false,
        artwork: UIImage? = nil,
        queueIndex: Int? = nil,
        queueCount: Int? = nil,
        shuffleEnabled: Bool? = nil,
        repeatEnabled: Bool? = nil,
        isLiked: Bool? = nil,
        enforceRemoteButtons: Bool = false
    ) {
        let safeRate = (playbackRate.isFinite && playbackRate > 0) ? playbackRate : 1.0
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title.isEmpty ? "KONG_TUBE" : title,
            MPMediaItemPropertyArtist: artist.isEmpty ? "KONG_TUBE" : artist,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? safeRate : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
            MPNowPlayingInfoPropertyIsLiveStream: isLive,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue
        ]
        if let albumTitle, !albumTitle.isEmpty {
            info[MPMediaItemPropertyAlbumTitle] = albumTitle
        }
        if let queueCount, queueCount > 0 {
            info[MPNowPlayingInfoPropertyPlaybackQueueCount] = queueCount
            if let queueIndex, queueIndex >= 0, queueIndex < queueCount {
                info[MPNowPlayingInfoPropertyPlaybackQueueIndex] = queueIndex
            }
        }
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

        let cmdCenter = MPRemoteCommandCenter.shared()
        if let shuffleEnabled {
            cmdCenter.changeShuffleModeCommand.currentShuffleType = shuffleEnabled ? .items : .off
        }
        if let repeatEnabled {
            cmdCenter.changeRepeatModeCommand.currentRepeatType = repeatEnabled ? .all : .off
        }
        if let isLiked {
            cmdCenter.likeCommand.isActive = isLiked
        }
        if enforceRemoteButtons {
            enforceTrackButtonsOnRemoteCenter()
        }
    }

    /// Ensures Lock Screen, Control Center, and CarPlay Now Playing always show Previous / Next Track buttons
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
        center.changeShuffleModeCommand.isEnabled = true
        center.changeRepeatModeCommand.isEnabled = true
        center.changePlaybackRateCommand.isEnabled = true
        center.likeCommand.isEnabled = true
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
        center.changeShuffleModeCommand.removeTarget(nil)
        center.changeRepeatModeCommand.removeTarget(nil)
        center.changePlaybackRateCommand.removeTarget(nil)
        center.likeCommand.removeTarget(nil)
        remoteCommandsConfigured = false
    }

    private func setupRemoteCommandsIfNeeded() {
        guard !remoteCommandsConfigured else { return }
        remoteCommandsConfigured = true

        let center = MPRemoteCommandCenter.shared()

        // Explicitly disable -10s / +10s skip buttons so Lock Screen, Control Center & CarPlay show Prev / Next Track
        center.skipForwardCommand.isEnabled = false
        center.skipBackwardCommand.isEnabled = false
        center.seekForwardCommand.isEnabled = false
        center.seekBackwardCommand.isEnabled = false

        let runSyncOnMain: (@MainActor () -> Void) -> Void = { block in
            if Thread.isMainThread {
                MainActor.assumeIsolated { block() }
            } else {
                DispatchQueue.main.sync {
                    MainActor.assumeIsolated { block() }
                }
            }
        }

        center.playCommand.isEnabled = true
        center.playCommand.addTarget { [weak self] _ in
            runSyncOnMain {
                self?.beginRemoteCommandKeepAlive()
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
            runSyncOnMain {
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
            runSyncOnMain {
                self?.beginRemoteCommandKeepAlive()
                self?.onPlayPause?()
            }
            return .success
        }

        center.nextTrackCommand.isEnabled = true
        center.nextTrackCommand.addTarget { [weak self] _ in
            runSyncOnMain {
                self?.beginRemoteCommandKeepAlive()
                self?.onNext?()
            }
            return .success
        }

        center.previousTrackCommand.isEnabled = true
        center.previousTrackCommand.addTarget { [weak self] _ in
            runSyncOnMain {
                self?.beginRemoteCommandKeepAlive()
                self?.onPrevious?()
            }
            return .success
        }

        center.changePlaybackPositionCommand.isEnabled = true
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let targetTime = posEvent.positionTime
            Task { @MainActor in self?.onSeek?(targetTime) }
            return .success
        }

        // CarPlay & Lock Screen Shuffle / Repeat / Playback Speed / Like controls
        center.changeShuffleModeCommand.isEnabled = true
        center.changeShuffleModeCommand.addTarget { [weak self] event in
            guard let shuffleEvent = event as? MPChangeShuffleModeCommandEvent else { return .commandFailed }
            let enable = shuffleEvent.shuffleType != .off
            Task { @MainActor in self?.onToggleShuffle?(enable) }
            return .success
        }

        center.changeRepeatModeCommand.isEnabled = true
        center.changeRepeatModeCommand.addTarget { [weak self] event in
            guard let repeatEvent = event as? MPChangeRepeatModeCommandEvent else { return .commandFailed }
            let enable = repeatEvent.repeatType != .off
            Task { @MainActor in self?.onToggleRepeat?(enable) }
            return .success
        }

        center.changePlaybackRateCommand.isEnabled = true
        center.changePlaybackRateCommand.supportedPlaybackRates = [0.75, 1.0, 1.25, 1.5, 1.75, 2.0]
        center.changePlaybackRateCommand.addTarget { [weak self] event in
            guard let rateEvent = event as? MPChangePlaybackRateCommandEvent else { return .commandFailed }
            let rate = Double(rateEvent.playbackRate)
            Task { @MainActor in self?.onChangePlaybackRate?(rate) }
            return .success
        }

        center.likeCommand.isEnabled = true
        center.likeCommand.localizedTitle = "บันทึกเข้าเพลย์ลิสต์"
        center.likeCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.onToggleLike?() }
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
        // Use ultra-quiet 1-LSB (-90.3 dB) inaudible dither instead of all-zero bytes so iOS mediaserverd
        // never optimizes away the keep-alive audio stream as idle silence during locked-screen transitions.
        var pcm = Data(count: Int(dataSize))
        pcm.withUnsafeMutableBytes { rawBuf in
            let samples = rawBuf.bindMemory(to: Int16.self)
            for i in 0..<samples.count {
                samples[i] = (i % 2 == 0) ? 1 : -1
            }
        }
        data.append(pcm)
        return data
    }
}
