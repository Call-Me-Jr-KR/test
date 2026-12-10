import AVFoundation
import MediaPlayer
import UIKit

@MainActor
final class AudioSessionManager {
    static let shared = AudioSessionManager()

    var onPlay: (() -> Void)?
    var onPause: (() -> Void)?
    var onTogglePlayPause: (() -> Void)?
    var onNext: (() -> Void)?
    var onPrevious: (() -> Void)?
    var onSeek: ((Double) -> Void)?
    var onRouteDisconnected: (() -> Void)?

    private var remoteConfigured = false
    private var categoryConfigured = false
    private var sessionActivated = false
    private var silentPlayer: AVAudioPlayer?
    private var keepAliveStopTask: Task<Void, Never>?
    private var bgTaskId: UIBackgroundTaskIdentifier = .invalid
    private var cachedArtSource: UIImage?
    private var cachedMPArtwork: MPMediaItemArtwork?

    private init() {
        let nc = NotificationCenter.default
        // NOTE: Do NOT call engine.pause() on AVAudioSession.interruptionNotification!
        // WKWebView plays audio in a separate WebContent process, which triggers .began on the
        // main app process whenever WebKit takes audio focus. Pausing WKWebView here creates
        // a 1-2 second self-killing loop! WebKit handles real phone-call interruptions natively.
        nc.addObserver(forName: AVAudioSession.interruptionNotification, object: AVAudioSession.sharedInstance(), queue: .main) { [weak self] note in
            guard let info = note.userInfo,
                  let rawType = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: rawType) else { return }
            if type == .began {
                Task { @MainActor in
                    // Only stop our silent keep-alive bridge; NEVER pause WKWebView!
                    self?.stopKeepAlive()
                }
            }
        }

        nc.addObserver(forName: AVAudioSession.routeChangeNotification, object: AVAudioSession.sharedInstance(), queue: .main) { [weak self] note in
            guard let info = note.userInfo,
                  let rawReason = info[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  AVAudioSession.RouteChangeReason(rawValue: rawReason) == .oldDeviceUnavailable else { return }
            Task { @MainActor in
                self?.stopKeepAlive()
                self?.onRouteDisconnected?()
            }
        }
    }

    func activateSession(forceCategory: Bool = false) {
        let session = AVAudioSession.sharedInstance()
        do {
            if !categoryConfigured || forceCategory {
                try session.setCategory(.playback, mode: .default, options: [])
                categoryConfigured = true
            }
            if !sessionActivated || forceCategory {
                try session.setActive(true)
                sessionActivated = true
            }
        } catch {
            categoryConfigured = false
            sessionActivated = false
        }
        setupRemoteCommandsIfNeeded()
        enforceTrackSkipButtons()
    }

    /// Runs a brief inaudible 1-LSB (-90dB) PCM loop ONLY during locked track transitions (auto-stops after 4s)
    /// so iOS never suspends WKWebView between songs and silentPlayer NEVER fights active playback!
    func startKeepAlive() {
        activateSession()
        if silentPlayer == nil {
            silentPlayer = Self.makeSilentPlayer()
        }
        if let p = silentPlayer, !p.isPlaying {
            if !p.play() {
                silentPlayer = Self.makeSilentPlayer()
                silentPlayer?.play()
            }
        }
        keepAliveStopTask?.cancel()
        keepAliveStopTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard let self, !Task.isCancelled else { return }
            self.stopKeepAlive()
        }
    }

    func stopKeepAlive() {
        keepAliveStopTask?.cancel()
        keepAliveStopTask = nil
        if silentPlayer?.isPlaying == true {
            silentPlayer?.stop()
        }
    }

    func beginTransitionBackgroundTask(useSilentKeepAlive: Bool = false) {
        activateSession()
        if useSilentKeepAlive {
            startKeepAlive()
        }
        endTransitionBackgroundTask()
        bgTaskId = UIApplication.shared.beginBackgroundTask(withName: "KONG_TUBE_TRANSITION") { [weak self] in
            Task { @MainActor in self?.endTransitionBackgroundTask() }
        }
        let captured = bgTaskId
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 15_000_000_000)
            guard let self, self.bgTaskId == captured else { return }
            self.endTransitionBackgroundTask()
        }
    }

    func endTransitionBackgroundTask() {
        if bgTaskId != .invalid {
            UIApplication.shared.endBackgroundTask(bgTaskId)
            bgTaskId = .invalid
        }
    }

    func updateNowPlaying(
        title: String,
        artist: String,
        isPlaying: Bool,
        duration: Double,
        elapsed: Double,
        rate: Double,
        isLive: Bool,
        artwork: UIImage?
    ) {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title.isEmpty ? "KONG_TUBE" : title,
            MPMediaItemPropertyArtist: artist.isEmpty ? "KONG_TUBE" : artist,
            MPMediaItemPropertyAlbumTitle: "KONG_TUBE",
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? max(0.5, rate) : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
            MPNowPlayingInfoPropertyIsLiveStream: isLive,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue
        ]
        if !isLive && duration.isFinite && duration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = duration
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = max(0, min(duration, elapsed.isFinite ? elapsed : 0))
        }
        if let artwork {
            if cachedArtSource !== artwork {
                cachedArtSource = artwork
                cachedMPArtwork = MPMediaItemArtwork(boundsSize: artwork.size) { _ in artwork }
            }
            if let mpArt = cachedMPArtwork {
                info[MPMediaItemPropertyArtwork] = mpArt
            }
        } else {
            cachedArtSource = nil
            cachedMPArtwork = nil
        }

        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    func currentSystemVolumePercent() -> Int {
        max(0, min(100, Int((AVAudioSession.sharedInstance().outputVolume * 100.0).rounded())))
    }

    private func enforceTrackSkipButtons() {
        let c = MPRemoteCommandCenter.shared()
        c.skipForwardCommand.isEnabled = false
        c.skipBackwardCommand.isEnabled = false
        c.seekForwardCommand.isEnabled = false
        c.seekBackwardCommand.isEnabled = false
        c.nextTrackCommand.isEnabled = true
        c.previousTrackCommand.isEnabled = true
        c.playCommand.isEnabled = true
        c.pauseCommand.isEnabled = true
        c.togglePlayPauseCommand.isEnabled = true
        c.changePlaybackPositionCommand.isEnabled = true
    }

    private func setupRemoteCommandsIfNeeded() {
        guard !remoteConfigured else { return }
        remoteConfigured = true
        let c = MPRemoteCommandCenter.shared()

        let runMain: (@MainActor () -> Void) -> Void = { block in
            if Thread.isMainThread {
                MainActor.assumeIsolated { block() }
            } else {
                DispatchQueue.main.sync { MainActor.assumeIsolated { block() } }
            }
        }

        c.playCommand.addTarget { [weak self] _ in
            runMain {
                self?.beginTransitionBackgroundTask(useSilentKeepAlive: false)
                self?.onPlay?()
            }
            return .success
        }
        c.pauseCommand.addTarget { [weak self] _ in
            runMain { self?.onPause?() }
            return .success
        }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in
            runMain {
                self?.beginTransitionBackgroundTask(useSilentKeepAlive: false)
                self?.onTogglePlayPause?()
            }
            return .success
        }
        c.nextTrackCommand.addTarget { [weak self] _ in
            runMain {
                self?.beginTransitionBackgroundTask(useSilentKeepAlive: UIApplication.shared.applicationState != .active)
                self?.onNext?()
            }
            return .success
        }
        c.previousTrackCommand.addTarget { [weak self] _ in
            runMain {
                self?.beginTransitionBackgroundTask(useSilentKeepAlive: UIApplication.shared.applicationState != .active)
                self?.onPrevious?()
            }
            return .success
        }
        c.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let ev = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let sec = ev.positionTime
            Task { @MainActor in self?.onSeek?(sec) }
            return .success
        }
    }

    private static func makeSilentPlayer() -> AVAudioPlayer? {
        let sampleRate: UInt32 = 8000
        let numSamples: UInt32 = sampleRate
        let dataSize: UInt32 = numSamples * 2
        var data = Data(capacity: Int(44 + dataSize))
        func appendLE<T: FixedWidthInteger>(_ v: T) {
            var le = v.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }
        data.append(contentsOf: [0x52, 0x49, 0x46, 0x46])
        appendLE(UInt32(36 + dataSize))
        data.append(contentsOf: [0x57, 0x41, 0x56, 0x45])
        data.append(contentsOf: [0x66, 0x6D, 0x74, 0x20])
        appendLE(UInt32(16))
        appendLE(UInt16(1))
        appendLE(UInt16(1))
        appendLE(sampleRate)
        appendLE(sampleRate * 2)
        appendLE(UInt16(2))
        appendLE(UInt16(16))
        data.append(contentsOf: [0x64, 0x61, 0x74, 0x61])
        appendLE(dataSize)
        var pcm = Data(count: Int(dataSize))
        pcm.withUnsafeMutableBytes { raw in
            let samples = raw.bindMemory(to: Int16.self)
            for i in 0..<samples.count {
                samples[i] = (i % 2 == 0) ? 1 : -1 // -90.3 dB inaudible dither
            }
        }
        data.append(pcm)
        guard let p = try? AVAudioPlayer(data: data) else { return nil }
        p.numberOfLoops = -1
        p.volume = 0.005
        p.prepareToPlay()
        return p
    }
}
