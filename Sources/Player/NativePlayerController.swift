import AVFoundation
import AVKit
import Foundation
import SwiftUI
import UIKit

enum PlaybackEngine: Equatable {
    case nativeAVPlayer
    case webFallback
}

enum PlaybackSourceKind: Equatable {
    case none
    case youtube
    case radio
    case localFile
    case webUrl
}

struct LocalAudioTrack: Identifiable, Equatable {
    let id = UUID()
    let title: String
    let fileURL: URL
}

@MainActor
final class NativePlayerController: ObservableObject {
    let settings: AppSettings
    let playlistStore: PlaylistStore
    let historyStore: HistoryStore
    let browser: WebBrowserStore
    let downloadManager: DownloadManager
    let avPlayer: AVQueuePlayer

    @Published var activeEngine: PlaybackEngine = .nativeAVPlayer
    @Published var sourceKind: PlaybackSourceKind = .none
    @Published var isPlayingOfflineVideo: Bool = false
    @Published var currentVideo: YouTubeVideoItem? = nil
    @Published var currentStream: ExtractedStream? = nil
    @Published var currentRadioStation: RadioStation? = nil
    @Published var localTracks: [LocalAudioTrack] = []
    @Published var currentLocalIndex: Int = -1
    @Published var currentTrackUrl: String = ""
    @Published private(set) var currentDownloadedItemId: UUID? = nil

    @Published var upNextQueue: [YouTubeVideoItem] = []
    @Published var playHistoryStack: [YouTubeVideoItem] = []
    @Published var activeYouTubePlaylistTitle: String? = nil
    @Published var activeYouTubePlaylistTracks: [YouTubeVideoItem] = []

    @Published var nowPlayingTitle: String = "KONG_TUBE"
    @Published var nowPlayingSubtitle: String = "ค้นหาเพลงหรือวิดีโอ YouTube ไร้โฆษณา"
    @Published var nowPlayingThumbnailUrl: String? = nil

    @Published var isPlaying: Bool = false
    @Published var isLoadingTrack: Bool = false
    @Published var isBuffering: Bool = false
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var playbackProgress: Double = 0
    @Published var streamStatusDetail: String = ""
    @Published var isCarPlayAudioConnected: Bool = AudioSessionManager.shared.isCarPlayAudioConnected

    // Playlist playback state
    @Published var playlistPlaybackActive: Bool = false
    @Published var currentTrackIndex: Int = -1
    private var playedShuffleIndices: Set<Int> = []

    // Sleep Timer state
    @Published var sleepRemainingSeconds: Int? = nil
    @Published var sleepSelectedMinutes: Int? = nil
    @Published var sleepAtEndOfTrack: Bool = false
    private var sleepEndDate: Date? = nil
    private var sleepTimer: Timer? = nil

    // UI overlays & alerts
    @Published var toastMessage: String? = nil
    @Published var showFullPlayer: Bool = false
    @Published var requestNativeFullscreen: Bool = false

    // SponsorBlock, Lyrics, RYD Stats, A-B Loop & Artwork
    @Published var sponsorSegments: [SponsorSegment] = []
    @Published var lastSkippedSegment: SponsorSegment? = nil
    @Published var currentLyrics: FetchedLyrics? = nil
    @Published var isLoadingLyrics: Bool = false
    @Published var lyricsErrorMessage: String? = nil
    @Published var currentVoteStats: VideoVoteStats? = nil
    @Published var loopPointA: Double? = nil
    @Published var loopPointB: Double? = nil
    @Published var currentArtworkImage: UIImage? = nil

    // Stream cache, AVQueuePlayer gapless pre-queue & internal observers
    private var preloadedStream: ExtractedStream? = nil
    private var preloadingVideoId: String? = nil
    private var failedPreloadVideoIds: Set<String> = []
    private var queuedNextItem: AVPlayerItem? = nil
    private var queuedNextVideo: YouTubeVideoItem? = nil
    private var queuedNextStream: ExtractedStream? = nil
    private var queuedNextPlaylistIndex: Int? = nil
    private var loadTask: Task<Void, Never>? = nil
    private var artworkTask: Task<Void, Never>? = nil
    private var sponsorTask: Task<Void, Never>? = nil
    private var sponsorUndoHideTask: Task<Void, Never>? = nil
    private var voteStatsTask: Task<Void, Never>? = nil
    private var lyricsTask: Task<Void, Never>? = nil
    private var skippedSegmentIds: Set<String> = []
    private var lastSavedPosAt: Date = .distantPast
    private var photoSaver: PhotoSaveHelper? = nil
    private var toastTask: Task<Void, Never>? = nil
    private var stopKeepAliveAfterPlayTask: Task<Void, Never>? = nil
    private var nativePlayWatchdogTask: Task<Void, Never>? = nil
    private var bgResumeCheckTask: Task<Void, Never>? = nil
    private var webEndWatchdogTask: Task<Void, Never>? = nil
    private var timeObserverToken: Any? = nil
    private var itemStatusObservation: NSKeyValueObservation? = nil
    private var currentItemObservation: NSKeyValueObservation? = nil
    private var playerControlObservation: NSKeyValueObservation? = nil
    private var itemEndedObserver: NSObjectProtocol? = nil
    private var itemFailedObserver: NSObjectProtocol? = nil
    private var lifecycleObservers: [NSObjectProtocol] = []
    private var fallbackAttemptedForVideoId: String? = nil
    private var triedClientsForCurrentVideo: Set<String> = []
    private var consecutiveBackgroundSkipCount: Int = 0
    private var userExplicitlyPaused: Bool = false
    private var lastUserPauseAt: Date = .distantPast
    private var transitionBgTaskId: UIBackgroundTaskIdentifier = .invalid
    private var lastPublishedDuration: Double = 0
    private var isInTrackTransition: Bool = false
    private var isAppInBackground: Bool = false
    private var backgroundTransitionAt: Date = .distantPast
    private var audioOnlyWasForcedForBackground: Bool = false
    private var hasHandledTrackEndForUrl: String = ""
    private var nativeStreamStartBaseline: Double = 0
    weak var activeVideoPlayerVC: AVPlayerViewController? = nil
    var isPiPActive: Bool = false

    var otaManager: OTAManager { browser.otaManager }
    var leakStore: UnblockedAdStore { browser.leakStore }

    var sleepTimerBadge: String? {
        if sleepAtEndOfTrack { return "จบเพลงนี้" }
        guard let sec = sleepRemainingSeconds, sec > 0 else { return nil }
        let m = sec / 60
        let s = sec % 60
        return String(format: "%d:%02d", m, s)
    }

    var engineBadgeText: String {
        switch activeEngine {
        case .nativeAVPlayer:
            if sourceKind == .radio { return "วิทยุ 24 ชม." }
            if sourceKind == .localFile {
                return currentDownloadedItemId != nil ? "ไฟล์ออฟไลน์" : "ไฟล์ในเครื่อง"
            }
            return settings.audioOnlyEco ? "โหมดเสียง" : "วิดีโอ HD"
        case .webFallback:
            return "โหมดวิดีโอสำรอง"
        }
    }

    var isCurrentTrackSaved: Bool {
        let targetUrl: String
        if let video = currentVideo {
            targetUrl = video.watchUrl
        } else if let station = currentRadioStation {
            targetUrl = station.streamUrl
        } else if sourceKind == .webUrl, !currentTrackUrl.isEmpty {
            targetUrl = currentTrackUrl
        } else {
            return false
        }
        return playlistStore.activePlaylist.tracks.contains {
            $0.url.caseInsensitiveCompare(targetUrl) == .orderedSame
        }
    }

    var canUseVideoPresentation: Bool {
        sourceKind == .youtube || isPlayingOfflineVideo
    }

    init(
        settings: AppSettings,
        playlistStore: PlaylistStore,
        historyStore: HistoryStore,
        browser: WebBrowserStore,
        downloadManager: DownloadManager
    ) {
        self.settings = settings
        self.playlistStore = playlistStore
        self.historyStore = historyStore
        self.browser = browser
        self.downloadManager = downloadManager

        let player = AVQueuePlayer()
        player.actionAtItemEnd = .advance
        player.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
        player.allowsExternalPlayback = true
        player.automaticallyWaitsToMinimizeStalling = true
        player.defaultRate = Float(settings.playbackSpeed)
        player.volume = settings.mixWithGames ? Float(max(0, min(100, settings.musicVolume))) / 100.0 : 1.0
        player.isMuted = settings.isMuted
        self.avPlayer = player

        setupAudioSessionCallbacks()
        setupAVPlayerObservers()
        setupWebFallbackCallbacks()
        setupAppLifecycleObservers()
        downloadManager.onStatusToast = { [weak self] msg in
            self?.showToast(msg)
        }
        browser.onToast = { [weak self] msg in
            self?.showToast(msg)
        }
        applyScreenSleepSetting()
    }

    // MARK: - Setup Observers & Callbacks

    private func setupAppLifecycleObservers() {
        let nc = NotificationCenter.default

        lifecycleObservers.append(
            nc.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    if self.sourceKind != .none && !self.userExplicitlyPaused &&
                        (self.isPlaying || self.isLoadingTrack || self.isBuffering || self.isInTrackTransition) {
                        self.stopKeepAliveAfterPlayTask?.cancel()
                        AudioSessionManager.shared.startBackgroundKeepAlive()
                    }
                }
            }
        )

        lifecycleObservers.append(
            nc.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.handleAppDidEnterBackground()
                }
            }
        )

        lifecycleObservers.append(
            nc.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.handleAppWillEnterForeground()
                }
            }
        )
    }

    private func handleAppDidEnterBackground() {
        isAppInBackground = true
        backgroundTransitionAt = Date()
        stopKeepAliveAfterPlayTask?.cancel()

        guard sourceKind != .none && !userExplicitlyPaused else { return }

        // Keep UIBackgroundModes(audio) continuously active in background so iOS NEVER suspends
        // the app mid-track or in the brief gap between tracks.
        AudioSessionManager.shared.startBackgroundKeepAlive()
        beginTrackTransitionKeepAlive()

        // Ensure the next track is pre-queued into AVQueuePlayer as pure M4A audio BEFORE current track ends!
        if activeEngine == .nativeAVPlayer && sourceKind == .youtube && !sleepAtEndOfTrack {
            preloadNextTrackIfNeeded(forceAudioOnly: true)
        }

        // Apple QA1668: When an AVPlayer with video is attached to AVPlayerViewController,
        // iOS automatically pauses playback on lock screen / swipe-home unless PiP is active
        // OR the player is detached from the view controller.
        bgResumeCheckTask?.cancel()
        bgResumeCheckTask = Task { @MainActor [weak self] in
            // Give automatic PiP ~180ms to engage when swiping Home from inline video
            try? await Task.sleep(nanoseconds: 180_000_000)
            guard let self, !Task.isCancelled, self.isAppInBackground, !self.userExplicitlyPaused else { return }

            if self.activeEngine == .nativeAVPlayer {
                if !self.isPiPActive {
                    self.activeVideoPlayerVC?.player = nil
                    self.setCurrentItemVideoTracksEnabled(false)
                }
                if self.avPlayer.currentItem != nil && self.avPlayer.timeControlStatus != .playing {
                    AudioSessionManager.shared.ensureSessionActive(force: true)
                    let rate: Float = (self.sourceKind == .radio) ? 1.0 : Float(self.settings.playbackSpeed)
                    self.avPlayer.playImmediately(atRate: rate)
                }
            }

            // Second safeguard check after iOS finishes background snapshot/suspension transition
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled, self.isAppInBackground, !self.userExplicitlyPaused else { return }
            if self.activeEngine == .nativeAVPlayer && self.avPlayer.currentItem != nil && self.avPlayer.timeControlStatus != .playing {
                if !self.isPiPActive {
                    self.activeVideoPlayerVC?.player = nil
                    self.setCurrentItemVideoTracksEnabled(false)
                }
                AudioSessionManager.shared.ensureSessionActive(force: true)
                let rate: Float = (self.sourceKind == .radio) ? 1.0 : Float(self.settings.playbackSpeed)
                self.avPlayer.playImmediately(atRate: rate)
            }

            try? await Task.sleep(nanoseconds: 900_000_000)
            guard !Task.isCancelled else { return }
            if !self.isInTrackTransition {
                self.endTrackTransitionKeepAlive()
            }
        }
    }

    private func handleAppWillEnterForeground() {
        isAppInBackground = false
        bgResumeCheckTask?.cancel()

        // Re-enable video tracks & re-attach AVPlayer to inline AVPlayerViewController
        setCurrentItemVideoTracksEnabled(true)
        if let vc = activeVideoPlayerVC, vc.player !== avPlayer {
            vc.player = avPlayer
        }

        // If a track advanced in background using Audio-Only to stay on native AVPlayer,
        // seamlessly upgrade back to Video HD when returning to foreground.
        if audioOnlyWasForcedForBackground && !settings.audioOnlyEco && sourceKind == .youtube,
           let video = currentVideo {
            audioOnlyWasForcedForBackground = false
            let resumeAt = currentTime
            let shouldPlay = isPlaying && !userExplicitlyPaused
            if let stream = currentStream, !stream.isExpired,
               let videoUrl = stream.preferredUrl(audioOnly: false) {
                startNativeStream(stream: stream, url: videoUrl, seekTo: resumeAt, autoPlay: shouldPlay)
            } else if activeEngine == .nativeAVPlayer {
                // Re-extract video stream in foreground at current timestamp
                let otaClients = otaManager.loadConfig()?.innertubeClients
                let targetId = video.id
                loadTask?.cancel()
                loadTask = Task { [weak self] in
                    let extracted = await YouTubeNativeService.extractStream(
                        videoId: targetId,
                        otaClients: otaClients,
                        preferAndroidVR: false,
                        requireVideo: true
                    )
                    guard let self, !Task.isCancelled, self.currentVideo?.id == targetId else { return }
                    if let stream = extracted, let videoUrl = stream.preferredUrl(audioOnly: false) {
                        self.startNativeStream(stream: stream, url: videoUrl, seekTo: self.currentTime, autoPlay: !self.userExplicitlyPaused)
                    }
                }
            }
        }

        if activeEngine == .nativeAVPlayer && isPlaying && !isInTrackTransition {
            scheduleStopKeepAliveInForeground()
        }
    }

    private func setCurrentItemVideoTracksEnabled(_ enabled: Bool) {
        guard let item = avPlayer.currentItem else { return }
        for track in item.tracks {
            if track.assetTrack?.mediaType == .video {
                track.isEnabled = enabled
            }
        }
    }

    private func scheduleStopKeepAliveInForeground() {
        stopKeepAliveAfterPlayTask?.cancel()
        stopKeepAliveAfterPlayTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard let self, !Task.isCancelled,
                  !self.isAppInBackground,
                  self.activeEngine == .nativeAVPlayer,
                  self.isPlaying,
                  !self.isInTrackTransition else { return }
            let nearEnd = self.duration > 0 && (self.duration - self.currentTime) <= 4.5
            if !nearEnd {
                AudioSessionManager.shared.stopBackgroundKeepAlive()
            }
        }
    }

    private func setupAudioSessionCallbacks() {
        let audio = AudioSessionManager.shared
        // Configure category at launch WITHOUT grabbing audio focus until user starts playback
        audio.configure(mixWithGames: settings.mixWithGames, activate: false)
        audio.onPlay = { [weak self] in self?.play() }
        audio.onPause = { [weak self] in self?.pause() }
        audio.onPlayPause = { [weak self] in self?.togglePlayPause() }
        audio.onNext = { [weak self] in self?.playNext() }
        audio.onPrevious = { [weak self] in self?.playPrevious() }
        audio.onSeek = { [weak self] seconds in self?.seek(to: seconds) }
        audio.onToggleShuffle = { [weak self] enable in
            guard let self else { return }
            self.settings.shuffleEnabled = enable
            self.publishNowPlaying()
        }
        audio.onToggleRepeat = { [weak self] enable in
            guard let self else { return }
            self.settings.repeatPlaylist = enable
            self.publishNowPlaying()
        }
        audio.onChangePlaybackRate = { [weak self] rate in
            self?.setPlaybackSpeed(rate)
        }
        audio.onToggleLike = { [weak self] in
            guard let self else { return }
            self.saveCurrentTrack()
            self.publishNowPlaying()
        }
        audio.onRouteConnected = { [weak self] isCarPlay in
            guard let self else { return }
            self.isCarPlayAudioConnected = isCarPlay
            if isCarPlay {
                // CarPlay requires exclusive playback session (not .mixWithOthers) for dashboard controls
                if self.settings.mixWithGames {
                    self.settings.mixWithGames = false
                    self.applyEffectiveAVPlayerVolume()
                }
                AudioSessionManager.shared.configure(mixWithGames: false, activate: self.sourceKind != .none)
                if self.sourceKind != .none {
                    self.publishNowPlaying(enforceRemoteButtons: true)
                }
            }
        }
        audio.onInterruptionBegan = { [weak self] in
            guard let self else { return }
            self.isPlaying = false
            if self.activeEngine == .webFallback {
                self.browser.sendMediaCommand("pause")
            } else {
                self.avPlayer.pause()
            }
            self.publishNowPlaying()
        }
        audio.onInterruptionEndedResume = { [weak self] in
            guard let self else { return }
            if !self.userExplicitlyPaused && self.sourceKind != .none {
                self.play()
            }
        }
        audio.onRouteDisconnected = { [weak self] in
            guard let self else { return }
            self.isCarPlayAudioConnected = AudioSessionManager.shared.isCarPlayAudioConnected
            if self.isPlaying {
                self.pause()
            }
        }
        audio.onMediaServicesReset = { [weak self] in
            guard let self else { return }
            if self.sourceKind != .none {
                self.publishNowPlaying(enforceRemoteButtons: true)
            }
        }
    }

    private func setupWebFallbackCallbacks() {
        browser.onWebNowPlayingUpdate = { [weak self] title, playing, progress, dur, elapsed in
            guard let self, self.activeEngine == .webFallback else { return }
            if self.userExplicitlyPaused && playing && Date().timeIntervalSince(self.lastUserPauseAt) < 1.0 {
                return
            }
            if !title.isEmpty && title != "KONG_TUBE" {
                self.nowPlayingTitle = title
            }
            let safeProgress = progress.isFinite ? max(0, min(1, progress)) : 0
            let safeDur = dur.isFinite && dur > 0 ? dur : 0
            let safeElapsed = elapsed.isFinite && elapsed >= 0 ? elapsed : 0
            self.isPlaying = playing
            self.playbackProgress = safeProgress
            self.duration = safeDur
            self.currentTime = safeElapsed
            if playing {
                self.isInTrackTransition = false
                self.streamStatusDetail = ""
                self.endTrackTransitionKeepAlive()
                self.checkABLoopAndPosition(at: safeElapsed, duration: safeDur)
                self.checkAndSkipSponsorSegment(at: safeElapsed)
                if safeProgress >= 0.45 {
                    self.preloadNextTrackIfNeeded()
                }
                // Schedule a native end-of-track watchdog when nearing end in Web Fallback
                // so even if iOS throttles JS timers on Lock Screen, we still advance to next track!
                if safeDur > 10 && !self.userExplicitlyPaused {
                    let remaining = safeDur - safeElapsed
                    if remaining <= 4.0 && remaining > 0 {
                        AudioSessionManager.shared.startBackgroundKeepAlive()
                        self.scheduleWebEndWatchdog(remainingSeconds: remaining, trackUrl: self.currentTrackUrl)
                    }
                }
            } else if safeDur > 0 {
                self.streamStatusDetail = ""
            }
            self.publishNowPlaying(enforceRemoteButtons: false)
        }
        browser.onWebTrackEnded = { [weak self] in
            guard let self, self.activeEngine == .webFallback else { return }
            self.webEndWatchdogTask?.cancel()
            self.handleTrackEnded()
        }
        browser.onWebRemoteCommand = { [weak self] cmd in
            guard let self, self.activeEngine == .webFallback else { return }
            switch cmd {
            case "play": self.play()
            case "pause": self.pause()
            case "next": self.playNext()
            case "prev": self.playPrevious()
            default: break
            }
        }
        browser.onWebNavigationError = { [weak self] errMsg in
            guard let self, self.activeEngine == .webFallback else { return }
            self.isLoadingTrack = false
            self.isBuffering = false
            self.streamStatusDetail = "Web Error: \(errMsg)"
            self.showToast("โหลดหน้าวิดีโอไม่สำเร็จ: \(errMsg)")
        }
    }

    private func scheduleWebEndWatchdog(remainingSeconds: Double, trackUrl: String) {
        webEndWatchdogTask?.cancel()
        let waitSec = max(1.2, remainingSeconds + 1.2)
        webEndWatchdogTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(waitSec * 1_000_000_000))
            guard let self, !Task.isCancelled,
                  self.activeEngine == .webFallback,
                  !self.userExplicitlyPaused,
                  self.currentTrackUrl == trackUrl,
                  self.hasHandledTrackEndForUrl != trackUrl else { return }
            self.handleTrackEnded()
        }
    }

    private func setupAVPlayerObservers() {
        let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
        timeObserverToken = avPlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self, self.activeEngine == .nativeAVPlayer else { return }
                let sec = CMTimeGetSeconds(time)
                guard sec.isFinite && sec >= 0 else { return }
                self.currentTime = sec
                // Cancel stall watchdog ONLY once playback has genuinely progressed past start baseline!
                if self.avPlayer.timeControlStatus == .playing && sec > self.nativeStreamStartBaseline + 0.35 {
                    self.nativePlayWatchdogTask?.cancel()
                    self.isBuffering = false
                    self.isLoadingTrack = false
                    self.streamStatusDetail = ""
                }
                if self.isPlaying && !self.userExplicitlyPaused {
                    self.checkABLoopAndPosition(at: sec, duration: self.duration)
                    self.checkAndSkipSponsorSegment(at: sec)
                }

                if let item = self.avPlayer.currentItem {
                    let itemDur = CMTimeGetSeconds(item.duration)
                    let effectiveDur: Double
                    if itemDur.isFinite && itemDur > 0 {
                        effectiveDur = itemDur
                    } else if let streamDur = self.currentStream?.durationSeconds, streamDur > 0 {
                        effectiveDur = streamDur
                    } else {
                        effectiveDur = 0
                    }

                    if effectiveDur > 0 {
                        self.duration = effectiveDur
                        self.playbackProgress = max(0, min(1, sec / effectiveDur))
                        // Republish Now Playing once duration resolves (e.g., local/downloaded files)
                        if self.lastPublishedDuration == 0 {
                            self.publishNowPlaying()
                        }
                        if self.playbackProgress >= 0.45 {
                            self.preloadNextTrackIfNeeded()
                        }
                        // Warm up silent bridge ~4.5s before track end (works for BOTH direct M4A and HLS!)
                        if (effectiveDur - sec) <= 4.5 && !self.userExplicitlyPaused && self.sourceKind != .radio {
                            AudioSessionManager.shared.startBackgroundKeepAlive()
                        }
                    } else {
                        self.duration = 0
                        self.playbackProgress = 0
                    }
                }
            }
        }

        // Detect gapless native AVQueuePlayer advance to pre-queued next track (0ms transition on Lock Screen!)
        currentItemObservation = avPlayer.observe(\.currentItem, options: [.new]) { [weak self] player, _ in
            Task { @MainActor in
                guard let self, self.activeEngine == .nativeAVPlayer else { return }
                if let current = player.currentItem, let queued = self.queuedNextItem, current === queued {
                    self.promoteQueuedNextTrack()
                }
            }
        }

        playerControlObservation = avPlayer.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
            Task { @MainActor in
                guard let self, self.activeEngine == .nativeAVPlayer else { return }
                switch player.timeControlStatus {
                case .playing:
                    self.isPlaying = true
                    self.isBuffering = false
                    self.isLoadingTrack = false
                    self.streamStatusDetail = ""
                    self.userExplicitlyPaused = false
                    self.isInTrackTransition = false
                    self.consecutiveBackgroundSkipCount = 0
                    self.endTrackTransitionKeepAlive()
                    AudioSessionManager.shared.ensureSessionActive()
                    self.publishNowPlaying(enforceRemoteButtons: true)
                    // Keep silent audio alive while backgrounded so iOS NEVER suspends between tracks;
                    // in foreground, stop silent keep-alive once AVPlayer is steadily playing to save battery.
                    let inBg = self.isAppInBackground || UIApplication.shared.applicationState != .active
                    if inBg {
                        self.stopKeepAliveAfterPlayTask?.cancel()
                        AudioSessionManager.shared.startBackgroundKeepAlive()
                    } else {
                        self.scheduleStopKeepAliveInForeground()
                    }
                case .waitingToPlayAtSpecifiedRate:
                    self.isBuffering = true
                case .paused:
                    let recentlyBackgrounded = Date().timeIntervalSince(self.backgroundTransitionAt) < 2.5
                    let inBg = self.isAppInBackground || UIApplication.shared.applicationState != .active
                    // If iOS auto-paused AVPlayer during lock-screen / swipe-home transition while user did NOT pause,
                    // keep audio session alive and immediately resume instead of letting playback die!
                    if !self.userExplicitlyPaused && (inBg || recentlyBackgrounded) &&
                        !self.isInTrackTransition && self.avPlayer.currentItem != nil {
                        if !self.isPiPActive {
                            self.activeVideoPlayerVC?.player = nil
                            self.setCurrentItemVideoTracksEnabled(false)
                        }
                        AudioSessionManager.shared.startBackgroundKeepAlive()
                        let rate: Float = (self.sourceKind == .radio) ? 1.0 : Float(self.settings.playbackSpeed)
                        self.avPlayer.play()
                        if self.avPlayer.currentItem?.status == .readyToPlay {
                            self.avPlayer.playImmediately(atRate: rate)
                        }
                        return
                    }
                    // CRITICAL: Do NOT write isPlaying=false to Lock Screen during an active track transition!
                    // Doing so causes iOS Lock Screen to flip to "Not Playing / ไม่มีการเล่น".
                    if self.isInTrackTransition && !self.userExplicitlyPaused {
                        return
                    }
                    self.isPlaying = false
                    self.isBuffering = false
                    self.stopKeepAliveAfterPlayTask?.cancel()
                    if !inBg || self.userExplicitlyPaused {
                        self.endTrackTransitionKeepAlive()
                        AudioSessionManager.shared.stopBackgroundKeepAlive()
                    }
                    self.publishNowPlaying()
                @unknown default:
                    break
                }
            }
        }

        itemEndedObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            Task { @MainActor in
                guard let self, self.activeEngine == .nativeAVPlayer else { return }
                guard let endedItem = notification.object as? AVPlayerItem else { return }
                // If AVQueuePlayer already gaplessly advanced to our pre-queued next item, just promote metadata!
                if let queued = self.queuedNextItem, self.avPlayer.currentItem === queued {
                    self.promoteQueuedNextTrack()
                    return
                }
                // If AVQueuePlayer(.advance) still has queuedNextItem right behind endedItem,
                // let AVQueuePlayer advance natively and promote via currentItemObservation (prevents double-skip!)
                if let queued = self.queuedNextItem,
                   self.avPlayer.items().count > 1,
                   self.avPlayer.items()[1] === queued {
                    return
                }
                // Otherwise handle normal end when no next item was pre-queued in AVQueuePlayer
                if endedItem === self.avPlayer.currentItem || self.avPlayer.currentItem == nil {
                    self.handleTrackEnded()
                }
            }
        }

        itemFailedObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            Task { @MainActor in
                guard let self, self.activeEngine == .nativeAVPlayer else { return }
                guard let failedItem = notification.object as? AVPlayerItem,
                      failedItem === self.avPlayer.currentItem else { return }
                if let video = self.currentVideo {
                    self.retryNextNativeClientOrFallback(for: video, reason: "สตรีมขัดข้องกลางคัน")
                } else {
                    self.isLoadingTrack = false
                    self.isBuffering = false
                    self.isPlaying = false
                    self.isInTrackTransition = false
                    self.endTrackTransitionKeepAlive()
                    AudioSessionManager.shared.stopBackgroundKeepAlive()
                    self.showToast("สตรีมขัดข้องกลางคัน")
                }
            }
        }
    }

    // MARK: - Toast Helper

    func showToast(_ message: String) {
        toastMessage = message
        toastTask?.cancel()
        toastTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard let self, !Task.isCancelled else { return }
            if self.toastMessage == message {
                self.toastMessage = nil
            }
        }
    }

    // MARK: - Play YouTube Video (Native AVPlayer Primary + WebView Auto-Fallback)

    func playVideo(
        _ video: YouTubeVideoItem,
        fromPlaylist: Bool = false,
        keepExistingQueue: Bool = false,
        recordHistory: Bool = true,
        openPlayer: Bool = false,
        pushToHistory: Bool = true
    ) {
        if let pid = video.playlistId, !pid.isEmpty {
            playYouTubePlaylist(playlistId: pid, title: video.title, openPlayer: openPlayer)
            return
        }

        loadTask?.cancel()
        nativePlayWatchdogTask?.cancel()
        stopKeepAliveAfterPlayTask?.cancel()
        webEndWatchdogTask?.cancel()
        if !fromPlaylist {
            playlistPlaybackActive = false
        }
        if !keepExistingQueue {
            activeYouTubePlaylistTitle = nil
            activeYouTubePlaylistTracks = []
        }
        if pushToHistory, let prev = currentVideo, prev.id != video.id {
            playHistoryStack.append(prev)
            if playHistoryStack.count > 30 { playHistoryStack.removeFirst() }
        }

        fallbackAttemptedForVideoId = nil
        triedClientsForCurrentVideo = []
        hasHandledTrackEndForUrl = ""
        userExplicitlyPaused = false
        lastUserPauseAt = .distantPast
        resetSponsorAndLyricsState()
        currentDownloadedItemId = nil
        currentLocalIndex = -1
        isPlayingOfflineVideo = false
        lastPublishedDuration = 0
        sourceKind = .youtube
        currentVideo = video
        currentRadioStation = nil
        currentTrackUrl = video.watchUrl
        nowPlayingTitle = video.title.isEmpty ? "กำลังโหลด..." : video.title
        nowPlayingSubtitle = video.channel.isEmpty ? "YouTube" : video.channel
        nowPlayingThumbnailUrl = video.thumbnailUrl
        currentTime = 0
        duration = 0
        playbackProgress = 0
        isLoadingTrack = true
        isBuffering = true

        if openPlayer {
            showFullPlayer = true
        }
        if recordHistory {
            historyStore.record(video)
        }
        loadArtworkImage(from: video.thumbnailUrl)
        fetchVideoExtrasIfNeeded(for: video.id)
        beginTrackTransitionKeepAlive()
        publishNowPlaying(enforceRemoteButtons: true)

        // Always fetch Up-Next related videos in background (for BOTH AVPlayer and Web Fallback!)
        if !fromPlaylist && !keepExistingQueue {
            let hideShorts = self.settings.hideYouTubeShorts
            let targetVideoId = video.id
            Task { [weak self] in
                let related = await YouTubeNativeService.fetchRelated(videoId: targetVideoId, hideShorts: hideShorts)
                await MainActor.run {
                    guard let self, self.currentVideo?.id == targetVideoId else { return }
                    if !related.isEmpty {
                        self.upNextQueue = related
                        self.preloadNextTrackIfNeeded()
                    }
                }
            }
        }

        let otaClients = otaManager.loadConfig()?.innertubeClients
        let isBg = isAppInBackground || (UIApplication.shared.applicationState == .background)
        // In background / lock screen, ALWAYS prefer native Audio-Only stream (M4A) so AVPlayer
        // plays seamlessly without ever needing WKWebView fallback or video decoding!
        let wantAudioOnly = self.settings.audioOnlyEco || isBg
        self.audioOnlyWasForcedForBackground = isBg && !self.settings.audioOnlyEco
        streamStatusDetail = "กำลังดึงสตรีม YouTube..."

        loadTask = Task { [weak self] in
            guard let self else { return }

            var extracted: ExtractedStream? = nil
            if let cached = self.preloadedStream, cached.videoId == video.id, !cached.isExpired,
               cached.preferredUrl(audioOnly: wantAudioOnly) != nil {
                extracted = cached
                self.preloadedStream = nil
            } else {
                extracted = await YouTubeNativeService.extractStream(
                    videoId: video.id,
                    otaClients: otaClients,
                    preferAndroidVR: wantAudioOnly,
                    requireVideo: !wantAudioOnly
                )
                if extracted == nil && self.settings.useWebSessionForYouTube,
                   let webAuth = await YouTubeNativeService.fetchWebViewYouTubeAuthHeaders() {
                    extracted = await YouTubeNativeService.extractStream(
                        videoId: video.id,
                        otaClients: otaClients,
                        preferAndroidVR: wantAudioOnly,
                        requireVideo: !wantAudioOnly,
                        webAuthHeaders: webAuth
                    )
                }
            }

            guard !Task.isCancelled else { return }

            if let stream = extracted, let targetUrl = stream.preferredUrl(audioOnly: wantAudioOnly) {
                self.triedClientsForCurrentVideo.insert(stream.sourceClient)
                let savedResume = self.savedPositionIfEligible(videoId: video.id, duration: stream.durationSeconds, isLive: stream.isLive)
                if savedResume > 10 {
                    let m = Int(savedResume) / 60
                    let s = Int(savedResume) % 60
                    self.showToast(String(format: "เล่นต่อจากที่ค้างไว้ (%d:%02d)", m, s))
                }
                self.startNativeStream(stream: stream, url: targetUrl, seekTo: savedResume, autoPlay: true)
            } else if isBg || UIApplication.shared.applicationState == .background {
                // Never fall back to a frozen background WKWebView while locked — try next track in queue!
                self.handleUnplayableInBackground(videoId: video.id, reason: "ดึงสตรีมไม่ได้ในแบ็กกราวด์")
            } else {
                self.fallbackToWebView(for: video)
            }
        }
    }

    private func replaceQueueWithSingleItem(_ item: AVPlayerItem?) {
        // CRITICAL: AVQueuePlayer requires removeAllItems() + insert(_:after: nil) instead of
        // AVPlayer.replaceCurrentItem(with:), which silently fails on an empty AVQueuePlayer!
        avPlayer.pause()
        avPlayer.removeAllItems()
        queuedNextItem = nil
        queuedNextVideo = nil
        queuedNextStream = nil
        queuedNextPlaylistIndex = nil
        if let item {
            if avPlayer.canInsert(item, after: nil) {
                avPlayer.insert(item, after: nil)
            } else {
                avPlayer.replaceCurrentItem(with: item)
            }
        }
    }

    private func clearQueuedNextItems() {
        let existing = avPlayer.items()
        if existing.count > 1 {
            for idx in 1..<existing.count {
                avPlayer.remove(existing[idx])
            }
        }
        queuedNextItem = nil
        queuedNextVideo = nil
        queuedNextStream = nil
        queuedNextPlaylistIndex = nil
    }

    private func handleUnplayableInBackground(videoId: String, reason: String) {
        guard currentVideo?.id == videoId else { return }
        if consecutiveBackgroundSkipCount < 3 {
            consecutiveBackgroundSkipCount += 1
            playNext()
        } else {
            consecutiveBackgroundSkipCount = 0
            isLoadingTrack = false
            isBuffering = false
            isPlaying = false
            isInTrackTransition = false
            streamStatusDetail = "เล่นสตรีมไม่สำเร็จ (\(reason))"
            endTrackTransitionKeepAlive()
            AudioSessionManager.shared.stopBackgroundKeepAlive()
            publishNowPlaying()
        }
    }

    private func startNativeStream(stream: ExtractedStream, url: URL, seekTo seconds: Double, autoPlay: Bool = true) {
        if activeEngine == .webFallback || browser.isWebFallbackActive {
            browser.stopAndIdle()
        }
        activeEngine = .nativeAVPlayer
        currentStream = stream
        streamStatusDetail = "กำลังโหลดเสียง..."

        if !stream.title.isEmpty {
            nowPlayingTitle = stream.title
        }
        if !stream.channel.isEmpty {
            nowPlayingSubtitle = stream.channel
        }
        if stream.durationSeconds > 0 {
            duration = stream.durationSeconds
        }
        historyStore.updateMetadata(videoId: stream.videoId, title: stream.title, channel: stream.channel)

        let asset = AVURLAsset(url: url, options: [AVURLAssetHTTPUserAgentKey: stream.userAgent])
        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = 20
        if settings.varispeedPitchEnabled {
            item.audioTimePitchAlgorithm = .varispeed
        }

        observePlayerItemStatus(item, videoForFallback: currentVideo)

        nativeStreamStartBaseline = max(0, seconds)
        AudioSessionManager.shared.startBackgroundKeepAlive()
        let inBg = isAppInBackground || UIApplication.shared.applicationState != .active
        if inBg && !isPiPActive {
            activeVideoPlayerVC?.player = nil
        }
        replaceQueueWithSingleItem(item)
        avPlayer.actionAtItemEnd = .advance
        avPlayer.defaultRate = Float(settings.playbackSpeed)
        applyEffectiveAVPlayerVolume()
        avPlayer.isMuted = settings.isMuted
        avPlayer.preventsDisplaySleepDuringVideoPlayback = !settings.audioOnlyEco

        if seconds > 1.0 && !stream.isLive {
            let cm = CMTime(seconds: seconds, preferredTimescale: 600)
            avPlayer.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] finished in
                Task { @MainActor in
                    guard finished, let self,
                          self.activeEngine == .nativeAVPlayer,
                          self.avPlayer.currentItem === item,
                          autoPlay,
                          !self.userExplicitlyPaused else { return }
                    self.avPlayer.play()
                    self.avPlayer.rate = Float(self.settings.playbackSpeed)
                }
            }
        } else if autoPlay {
            avPlayer.play()
        } else {
            avPlayer.pause()
        }
        publishNowPlaying(enforceRemoteButtons: true)

        // Immediately pre-queue the next track into AVQueuePlayer so Lock Screen Next & Auto-Next are 0ms gapless!
        if !sleepAtEndOfTrack && !settings.repeatOneEnabled {
            preloadNextTrackIfNeeded(forceAudioOnly: inBg)
        }

        // Watchdog: if AVPlayer stalls or fails silently (e.g. HTTP 403 PO-token after initial 2-byte header)
        // and playback time has NOT genuinely advanced after 4.5s, retry alternate client or Clean WebView!
        nativePlayWatchdogTask?.cancel()
        if autoPlay, let video = currentVideo {
            let expectedVideoId = video.id
            let baseline = nativeStreamStartBaseline
            nativePlayWatchdogTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 4_500_000_000)
                guard let self, !Task.isCancelled,
                      self.activeEngine == .nativeAVPlayer,
                      self.currentVideo?.id == expectedVideoId,
                      !self.userExplicitlyPaused else { return }
                let genuinelyPlaying = self.avPlayer.timeControlStatus == .playing && self.currentTime > baseline + 0.35
                if !genuinelyPlaying {
                    self.retryNextNativeClientOrFallback(for: video, reason: "สตรีมไม่ตอบสนอง")
                }
            }
        }
    }

    private func retryNextNativeClientOrFallback(for video: YouTubeVideoItem, reason: String) {
        let videoId = video.id
        let otaClients = otaManager.loadConfig()?.innertubeClients
        let isBg = isAppInBackground || (UIApplication.shared.applicationState == .background)
        let wantAudioOnly = settings.audioOnlyEco || isBg
        let excluded = triedClientsForCurrentVideo
        let useWebSession = settings.useWebSessionForYouTube

        streamStatusDetail = "กำลังลองเซิร์ฟเวอร์สำรอง..."
        loadTask?.cancel()
        loadTask = Task { [weak self] in
            guard let self else { return }
            let webAuth: [String: String]? = useWebSession
                ? await YouTubeNativeService.fetchWebViewYouTubeAuthHeaders()
                : nil
            if let alt = await YouTubeNativeService.extractStream(
                videoId: videoId,
                otaClients: otaClients,
                preferAndroidVR: !excluded.contains("ANDROID_VR"),
                requireVideo: !wantAudioOnly,
                excludingClients: excluded,
                webAuthHeaders: webAuth
            ),
               !Task.isCancelled,
               self.currentVideo?.id == videoId,
               let altUrl = alt.preferredUrl(audioOnly: wantAudioOnly) {
                self.triedClientsForCurrentVideo.insert(alt.sourceClient)
                self.startNativeStream(stream: alt, url: altUrl, seekTo: self.currentTime, autoPlay: !self.userExplicitlyPaused)
                return
            }

            guard !Task.isCancelled, self.currentVideo?.id == videoId else { return }
            let stillBg = self.isAppInBackground || (UIApplication.shared.applicationState == .background)
            if stillBg {
                self.handleUnplayableInBackground(videoId: videoId, reason: reason)
            } else if self.fallbackAttemptedForVideoId != videoId {
                self.fallbackAttemptedForVideoId = videoId
                self.fallbackToWebView(for: video)
            } else {
                self.isLoadingTrack = false
                self.isBuffering = false
                self.isPlaying = false
                self.isInTrackTransition = false
                self.streamStatusDetail = "เล่นสตรีมนี้ไม่สำเร็จ: \(reason)"
                self.endTrackTransitionKeepAlive()
                AudioSessionManager.shared.stopBackgroundKeepAlive()
                self.showToast("เล่นสตรีมนี้ไม่สำเร็จ")
            }
        }
    }

    private func observePlayerItemStatus(_ item: AVPlayerItem, videoForFallback: YouTubeVideoItem?) {
        itemStatusObservation?.invalidate()
        itemStatusObservation = item.observe(\.status, options: [.new]) { [weak self] observed, _ in
            Task { @MainActor in
                guard let self, self.activeEngine == .nativeAVPlayer, self.avPlayer.currentItem === observed else { return }
                if observed.status == .failed {
                    let errDesc = observed.error?.localizedDescription ?? "Stream failed"
                    if let video = videoForFallback {
                        self.retryNextNativeClientOrFallback(for: video, reason: errDesc)
                    } else {
                        self.isLoadingTrack = false
                        self.isBuffering = false
                        self.isPlaying = false
                        self.isInTrackTransition = false
                        self.streamStatusDetail = "เล่นสตรีมไม่สำเร็จ: \(errDesc)"
                        self.endTrackTransitionKeepAlive()
                        AudioSessionManager.shared.stopBackgroundKeepAlive()
                        self.showToast("เล่นสตรีมนี้ไม่สำเร็จ")
                    }
                } else if observed.status == .readyToPlay {
                    self.isLoadingTrack = false
                    let inBg = self.isAppInBackground || UIApplication.shared.applicationState != .active
                    if inBg && !self.isPiPActive {
                        self.activeVideoPlayerVC?.player = nil
                        self.setCurrentItemVideoTracksEnabled(false)
                    }
                    // Start playback cleanly respecting automaticallyWaitsToMinimizeStalling
                    // (do NOT call playImmediately(atRate:) here, which fakes .playing on empty buffers!)
                    if !self.userExplicitlyPaused {
                        AudioSessionManager.shared.ensureSessionActive()
                        let targetRate: Float = (self.sourceKind == .radio) ? 1.0 : Float(self.settings.playbackSpeed)
                        self.avPlayer.defaultRate = targetRate
                        self.avPlayer.play()
                        if self.avPlayer.timeControlStatus == .playing && abs(self.avPlayer.rate - targetRate) > 0.01 {
                            self.avPlayer.rate = targetRate
                        }
                    }
                }
            }
        }
    }

    private func fallbackToWebView(for video: YouTubeVideoItem) {
        nativePlayWatchdogTask?.cancel()
        stopKeepAliveAfterPlayTask?.cancel()
        avPlayer.pause()
        replaceQueueWithSingleItem(nil)
        activeEngine = .webFallback
        sourceKind = .youtube
        isLoadingTrack = false
        isBuffering = false
        streamStatusDetail = "กำลังโหลดโหมดวิดีโอสำรอง..."
        beginTrackTransitionKeepAlive()
        browser.prepareForWebFallback(cleanPlayer: true)
        let watchUrl = (settings.userAgentMode == "desktop")
            ? "https://www.youtube.com/watch?v=\(video.id)"
            : "https://m.youtube.com/watch?v=\(video.id)"
        browser.navigateSmart(watchUrl, resetPlaylist: !playlistPlaybackActive)
        showToast("สลับไปโหมดวิดีโอสำรอง")
    }

    func retryCurrentPlayback() {
        if let video = currentVideo {
            if activeEngine == .nativeAVPlayer && fallbackAttemptedForVideoId != video.id {
                fallbackAttemptedForVideoId = video.id
                fallbackToWebView(for: video)
            } else if activeEngine == .webFallback {
                streamStatusDetail = "Web Fallback • กำลังโหลดใหม่..."
                browser.prepareForWebFallback(cleanPlayer: true)
                let watchUrl = (settings.userAgentMode == "desktop")
                    ? "https://www.youtube.com/watch?v=\(video.id)"
                    : "https://m.youtube.com/watch?v=\(video.id)"
                browser.navigateSmart(watchUrl, resetPlaylist: !playlistPlaybackActive)
            } else {
                playVideo(video, fromPlaylist: playlistPlaybackActive, keepExistingQueue: true, recordHistory: false, openPlayer: false, pushToHistory: false)
            }
        } else if let station = currentRadioStation {
            playRadioStation(station, fromPlaylist: playlistPlaybackActive)
        } else if !currentTrackUrl.isEmpty {
            playUrl(currentTrackUrl, title: nowPlayingTitle, fromPlaylist: playlistPlaybackActive)
        }
    }

    private func beginTrackTransitionKeepAlive() {
        isInTrackTransition = true
        stopKeepAliveAfterPlayTask?.cancel()
        AudioSessionManager.shared.startBackgroundKeepAlive()
        endTrackTransitionKeepAlive()
        transitionBgTaskId = UIApplication.shared.beginBackgroundTask(withName: "KONG_TUBE_TRACK_TRANSITION") { [weak self] in
            Task { @MainActor in
                self?.endTrackTransitionKeepAlive()
            }
        }
    }

    private func endTrackTransitionKeepAlive() {
        if transitionBgTaskId != .invalid {
            UIApplication.shared.endBackgroundTask(transitionBgTaskId)
            transitionBgTaskId = .invalid
        }
    }

    // MARK: - Play YouTube Playlist / Mix Directly via Native AVPlayer

    func playYouTubePlaylist(
        playlistId: String,
        title: String? = nil,
        startVideoId: String? = nil,
        openPlayer: Bool = false
    ) {
        loadTask?.cancel()
        playlistPlaybackActive = false
        isLoadingTrack = true
        showToast("กำลังโหลดเพลย์ลิสต์ YouTube...")

        loadTask = Task { [weak self] in
            guard let self else { return }
            let fetched = await YouTubeNativeService.fetchPlaylistTracks(
                playlistId: playlistId,
                initialVideoId: startVideoId
            )
            guard !Task.isCancelled else { return }

            guard !fetched.tracks.isEmpty else {
                self.isLoadingTrack = false
                self.showToast("ไม่พบเพลงในเพลย์ลิสต์นี้ (อาจตั้งเป็น Private)")
                return
            }

            let resolvedTitle = (title?.isEmpty == false) ? title! : fetched.title
            self.activeYouTubePlaylistTitle = resolvedTitle
            self.activeYouTubePlaylistTracks = fetched.tracks

            var ordered = fetched.tracks
            if let startId = startVideoId,
               let startIdx = ordered.firstIndex(where: { $0.id == startId }),
               startIdx > 0 {
                let tail = Array(ordered[startIdx...])
                let head = Array(ordered[..<startIdx])
                ordered = tail + head
            }

            let first = ordered.removeFirst()
            self.upNextQueue = ordered
            self.showToast("โหลดสำเร็จ: \(resolvedTitle) (\(fetched.tracks.count) เพลง)")
            self.playVideo(first, fromPlaylist: false, keepExistingQueue: true, openPlayer: openPlayer)
        }
    }

    func playFromUpNext(_ video: YouTubeVideoItem) {
        if let idx = upNextQueue.firstIndex(where: { $0.id == video.id }) {
            upNextQueue.remove(at: idx)
        }
        playVideo(video, fromPlaylist: false, keepExistingQueue: true)
    }

    func saveYouTubePlaylistToLibrary(playlistId: String, fallbackTitle: String) {
        showToast("กำลังดึงเพลงเข้าคลัง...")
        Task { [weak self] in
            guard let self else { return }
            let fetched = await YouTubeNativeService.fetchPlaylistTracks(playlistId: playlistId)
            guard !fetched.tracks.isEmpty else {
                self.showToast("ดึงเพลย์ลิสต์ไม่สำเร็จ (อาจเป็น Private)")
                return
            }
            let plName = fetched.title == "YouTube Playlist" && !fallbackTitle.isEmpty ? fallbackTitle : fetched.title
            let tracks = fetched.tracks.map { PlaylistTrack(title: $0.title, url: $0.watchUrl) }
            self.playlistStore.createPlaylist(name: plName, tracks: tracks)
            self.resetPlaylistPlaybackState()
            self.showToast("บันทึก \"\(plName)\" (\(tracks.count) เพลง) เข้า Library แล้ว!")
        }
    }

    func saveActiveYouTubePlaylistToLibrary() {
        guard !activeYouTubePlaylistTracks.isEmpty else { return }
        let name = activeYouTubePlaylistTitle ?? "YouTube Playlist"
        let tracks = activeYouTubePlaylistTracks.map { PlaylistTrack(title: $0.title, url: $0.watchUrl) }
        playlistStore.createPlaylist(name: name, tracks: tracks)
        resetPlaylistPlaybackState()
        showToast("บันทึก \"\(name)\" (\(tracks.count) เพลง) เข้า Library แล้ว!")
    }

    func resetPlaylistPlaybackState() {
        currentTrackIndex = -1
        playlistPlaybackActive = false
        playedShuffleIndices.removeAll()
    }

    // MARK: - Play Any URL (YouTube, Direct Stream, or Web Fallback)

    func playUrl(_ rawUrl: String, title: String? = nil, fromPlaylist: Bool = false) {
        let trimmed = rawUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if trimmed.caseInsensitiveCompare("litetune://radio") == .orderedSame {
            if let first = RadioStation.presets.first {
                playRadioStation(first)
            }
            return
        }

        if !fromPlaylist, let playlistId = YouTubeNativeService.extractPlaylistId(from: trimmed) {
            let startVid = YouTubeNativeService.extractVideoId(from: trimmed)
            playYouTubePlaylist(playlistId: playlistId, title: title, startVideoId: startVid, openPlayer: true)
            return
        }

        if let videoId = YouTubeNativeService.extractVideoId(from: trimmed) {
            let item = YouTubeVideoItem(
                id: videoId,
                title: title ?? "YouTube Video",
                channel: "YouTube"
            )
            playVideo(item, fromPlaylist: fromPlaylist)
            return
        }

        guard let parsed = URL(string: trimmed),
              let scheme = parsed.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            showToast("ลิงก์ไม่ถูกต้อง (ต้องขึ้นต้นด้วย http:// หรือ https://)")
            return
        }

        let lowerPath = parsed.path.lowercased()
        let lowerHost = (parsed.host ?? "").lowercased()
        let isDirectAudio = lowerPath.hasSuffix(".mp3") || lowerPath.hasSuffix(".m4a") || lowerPath.hasSuffix(".aac") ||
            lowerPath.hasSuffix(".wav") || lowerPath.hasSuffix(".flac") || lowerPath.hasSuffix(".m3u8") ||
            lowerHost.hasPrefix("ice1.") || lowerHost.hasPrefix("ice2.") || lowerHost.hasPrefix("stream.")

        if isDirectAudio {
            let station = RadioStation(
                id: trimmed,
                name: title ?? "Custom Audio Stream",
                desc: trimmed,
                streamUrl: trimmed
            )
            playRadioStation(station, fromPlaylist: fromPlaylist)
            return
        }

        // Non-YouTube web URL (e.g. SoundCloud) -> play in WebView fallback with KONG SHIELD
        loadTask?.cancel()
        artworkTask?.cancel()
        stopKeepAliveAfterPlayTask?.cancel()
        webEndWatchdogTask?.cancel()
        hasHandledTrackEndForUrl = ""
        if !fromPlaylist {
            playlistPlaybackActive = false
        }
        avPlayer.pause()
        replaceQueueWithSingleItem(nil)
        activeEngine = .webFallback
        sourceKind = .webUrl
        userExplicitlyPaused = false
        lastUserPauseAt = .distantPast
        resetSponsorAndLyricsState()
        currentDownloadedItemId = nil
        currentLocalIndex = -1
        isPlayingOfflineVideo = false
        currentVideo = nil
        currentStream = nil
        currentRadioStation = nil
        currentArtworkImage = nil
        currentTime = 0
        duration = 0
        playbackProgress = 0
        lastPublishedDuration = 0
        isLoadingTrack = false
        isBuffering = false
        currentTrackUrl = trimmed
        nowPlayingTitle = title ?? trimmed
        nowPlayingSubtitle = parsed.host ?? "Web"
        nowPlayingThumbnailUrl = nil
        streamStatusDetail = "Web Fallback • กำลังโหลดหน้าเว็บ..."
        beginTrackTransitionKeepAlive()
        browser.prepareForWebFallback(cleanPlayer: false)
        browser.navigateSmart(trimmed, resetPlaylist: !fromPlaylist)
        publishNowPlaying(enforceRemoteButtons: true)
        showFullPlayer = true
    }

    // MARK: - Native Radio & Local Files (via AVPlayer)

    func playRadioStation(_ station: RadioStation, fromPlaylist: Bool = false) {
        guard let url = URL(string: station.streamUrl),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            showToast("ลิงก์สตรีมวิทยุไม่ถูกต้อง")
            return
        }
        loadTask?.cancel()
        artworkTask?.cancel()
        stopKeepAliveAfterPlayTask?.cancel()
        webEndWatchdogTask?.cancel()
        hasHandledTrackEndForUrl = ""
        browser.stopAndIdle()

        if !fromPlaylist {
            playlistPlaybackActive = false
        }
        activeEngine = .nativeAVPlayer
        sourceKind = .radio
        userExplicitlyPaused = false
        lastUserPauseAt = .distantPast
        resetSponsorAndLyricsState()
        currentDownloadedItemId = nil
        currentLocalIndex = -1
        isPlayingOfflineVideo = false
        currentVideo = nil
        currentStream = nil
        currentRadioStation = station
        currentTrackUrl = station.streamUrl
        nowPlayingTitle = station.name
        nowPlayingSubtitle = station.desc + " • Radio 24 ชม."
        nowPlayingThumbnailUrl = nil
        currentArtworkImage = nil
        currentTime = 0
        duration = 0
        playbackProgress = 0
        lastPublishedDuration = 0
        isLoadingTrack = true

        let item = AVPlayerItem(url: url)
        observePlayerItemStatus(item, videoForFallback: nil)

        beginTrackTransitionKeepAlive()
        replaceQueueWithSingleItem(item)
        avPlayer.defaultRate = 1.0
        applyEffectiveAVPlayerVolume()
        avPlayer.isMuted = settings.isMuted
        avPlayer.preventsDisplaySleepDuringVideoPlayback = false
        avPlayer.play()
        publishNowPlaying(enforceRemoteButtons: true)
    }

    func importAndPlayLocalFiles(urls: [URL]) {
        guard !urls.isEmpty else { return }
        let localDir = AppStoragePaths.appSupportDir.appendingPathComponent("local_audio", isDirectory: true)
        showToast("กำลังนำเข้าไฟล์เพลง...")

        Task { [weak self] in
            let copied: [LocalAudioTrack] = await Task.detached(priority: .utility) {
                try? FileManager.default.createDirectory(at: localDir, withIntermediateDirectories: true)
                var result: [LocalAudioTrack] = []
                for url in urls {
                    let accessed = url.startAccessingSecurityScopedResource()
                    defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                    let filename = url.lastPathComponent
                    let dest = localDir.appendingPathComponent("\(UUID().uuidString.prefix(6))_\(filename)")
                    if (try? FileManager.default.copyItem(at: url, to: dest)) != nil {
                        let cleanName = url.deletingPathExtension().lastPathComponent
                        result.append(LocalAudioTrack(title: cleanName, fileURL: dest))
                    }
                }
                return result
            }.value

            await MainActor.run {
                guard let self else { return }
                let startIdx = self.localTracks.count
                self.localTracks.append(contentsOf: copied)
                if !copied.isEmpty {
                    self.playLocalTrack(at: startIdx)
                    self.showToast("เพิ่มไฟล์เพลงแล้ว \(copied.count) ไฟล์")
                } else {
                    self.showToast("ไม่สามารถเปิดไฟล์เพลงนี้ได้")
                }
            }
        }
    }

    func removeLocalTrack(at index: Int) {
        guard localTracks.indices.contains(index) else { return }
        let removed = localTracks.remove(at: index)
        try? FileManager.default.removeItem(at: removed.fileURL)
        if currentLocalIndex == index {
            currentLocalIndex = -1
            if sourceKind == .localFile && currentDownloadedItemId == nil {
                pause()
            }
        } else if currentLocalIndex > index {
            currentLocalIndex -= 1
        }
    }

    func clearLocalTracks() {
        for t in localTracks {
            try? FileManager.default.removeItem(at: t.fileURL)
        }
        localTracks.removeAll()
        if sourceKind == .localFile && currentDownloadedItemId == nil {
            currentLocalIndex = -1
            pause()
        }
    }

    func playLocalTrack(at index: Int) {
        guard index >= 0, index < localTracks.count else { return }
        let track = localTracks[index]
        loadTask?.cancel()
        artworkTask?.cancel()
        stopKeepAliveAfterPlayTask?.cancel()
        webEndWatchdogTask?.cancel()
        hasHandledTrackEndForUrl = ""
        browser.stopAndIdle()

        playlistPlaybackActive = false
        userExplicitlyPaused = false
        lastUserPauseAt = .distantPast
        resetSponsorAndLyricsState()
        currentDownloadedItemId = nil
        activeEngine = .nativeAVPlayer
        sourceKind = .localFile
        isPlayingOfflineVideo = false
        currentLocalIndex = index
        currentVideo = nil
        currentStream = nil
        currentRadioStation = nil
        currentTrackUrl = track.fileURL.absoluteString
        nowPlayingTitle = track.title
        nowPlayingSubtitle = "ไฟล์ในเครื่อง (\(index + 1)/\(localTracks.count))"
        nowPlayingThumbnailUrl = nil
        currentArtworkImage = nil
        currentTime = 0
        duration = 0
        playbackProgress = 0
        lastPublishedDuration = 0

        loadEmbeddedOrRemoteArtwork(fileURL: track.fileURL, remoteUrlString: nil)

        let item = AVPlayerItem(url: track.fileURL)
        if settings.varispeedPitchEnabled {
            item.audioTimePitchAlgorithm = .varispeed
        }
        observePlayerItemStatus(item, videoForFallback: nil)

        beginTrackTransitionKeepAlive()
        replaceQueueWithSingleItem(item)
        avPlayer.defaultRate = Float(settings.playbackSpeed)
        applyEffectiveAVPlayerVolume()
        avPlayer.isMuted = settings.isMuted
        avPlayer.preventsDisplaySleepDuringVideoPlayback = false
        avPlayer.play()
        publishNowPlaying(enforceRemoteButtons: true)
    }

    // MARK: - Offline Downloaded Media Playback & Download Shortcuts

    func playDownloadedItem(_ item: DownloadedMediaItem, openPlayer: Bool = true) {
        let url = downloadManager.fileURL(for: item)
        guard FileManager.default.fileExists(atPath: url.path) else {
            showToast("ไม่พบไฟล์ในเครื่องแล้ว")
            return
        }
        loadTask?.cancel()
        artworkTask?.cancel()
        stopKeepAliveAfterPlayTask?.cancel()
        webEndWatchdogTask?.cancel()
        hasHandledTrackEndForUrl = ""
        browser.stopAndIdle()

        playlistPlaybackActive = false
        userExplicitlyPaused = false
        lastUserPauseAt = .distantPast
        resetSponsorAndLyricsState()
        currentDownloadedItemId = item.id
        currentLocalIndex = -1
        activeEngine = .nativeAVPlayer
        sourceKind = .localFile
        isPlayingOfflineVideo = item.isVideo
        currentVideo = nil
        currentStream = nil
        currentRadioStation = nil
        currentTrackUrl = url.absoluteString
        nowPlayingTitle = item.title
        if let artist = item.artist, !artist.isEmpty {
            nowPlayingSubtitle = "\(artist) • \(item.format) • \(item.formattedSize)"
        } else {
            nowPlayingSubtitle = "ไฟล์ออฟไลน์ (\(item.format) • \(item.formattedSize))"
        }
        nowPlayingThumbnailUrl = item.thumbnailUrl
        currentArtworkImage = nil
        currentTime = 0
        duration = 0
        playbackProgress = 0
        lastPublishedDuration = 0

        loadEmbeddedOrRemoteArtwork(fileURL: url, remoteUrlString: item.thumbnailUrl)

        let avItem = AVPlayerItem(url: url)
        if settings.varispeedPitchEnabled {
            avItem.audioTimePitchAlgorithm = .varispeed
        }
        observePlayerItemStatus(avItem, videoForFallback: nil)

        beginTrackTransitionKeepAlive()
        replaceQueueWithSingleItem(avItem)
        avPlayer.defaultRate = Float(settings.playbackSpeed)
        applyEffectiveAVPlayerVolume()
        avPlayer.isMuted = settings.isMuted
        avPlayer.preventsDisplaySleepDuringVideoPlayback = item.isVideo
        avPlayer.play()
        publishNowPlaying(enforceRemoteButtons: true)

        if openPlayer && item.isVideo {
            showFullPlayer = true
        }
    }

    func stopIfPlayingDownloadedItem(_ id: UUID) {
        guard currentDownloadedItemId == id else { return }
        pause()
        replaceQueueWithSingleItem(nil)
        currentDownloadedItemId = nil
        isPlayingOfflineVideo = false
        sourceKind = .none
        nowPlayingTitle = "KONG_TUBE"
        nowPlayingSubtitle = "ค้นหาเพลงหรือวิดีโอ YouTube ไร้โฆษณา"
        publishNowPlaying()
    }

    func downloadVideoAudio(_ video: YouTubeVideoItem) {
        downloadManager.downloadYouTubeAudio(
            video: video,
            otaClients: otaManager.loadConfig()?.innertubeClients,
            useWebSession: settings.useWebSessionForYouTube
        )
        showToast("เริ่มดาวน์โหลดเสียง (M4A): \(video.title.prefix(24))")
    }

    func downloadVideoMP4(_ video: YouTubeVideoItem) {
        downloadManager.downloadYouTubeVideo(
            video: video,
            otaClients: otaManager.loadConfig()?.innertubeClients,
            useWebSession: settings.useWebSessionForYouTube
        )
        showToast("เริ่มดาวน์โหลดวิดีโอ (MP4): \(video.title.prefix(24))")
    }

    func downloadCurrentAudio() {
        guard let video = currentVideo else {
            showToast("รองรับดาวน์โหลดเสียงสำหรับวิดีโอ YouTube")
            return
        }
        downloadVideoAudio(video)
    }

    func downloadCurrentVideo() {
        guard let video = currentVideo else {
            showToast("รองรับดาวน์โหลด MP4 สำหรับวิดีโอ YouTube")
            return
        }
        downloadVideoMP4(video)
    }

    // MARK: - Playback Controls

    @discardableResult
    private func startDefaultPlaybackIfIdle() -> Bool {
        if let recent = historyStore.recentVideos.first {
            playVideo(recent, openPlayer: false)
            return true
        }
        if !playlistStore.activePlaylist.tracks.isEmpty {
            startPlaylistFrom(index: 0)
            return true
        }
        if let offline = downloadManager.downloadedItems.first {
            playDownloadedItem(offline, openPlayer: false)
            return true
        }
        if let station = RadioStation.presets.first {
            playRadioStation(station)
            return true
        }
        return false
    }

    func play() {
        if sourceKind == .none {
            _ = startDefaultPlaybackIfIdle()
            return
        }
        userExplicitlyPaused = false
        lastUserPauseAt = .distantPast
        if activeEngine == .webFallback {
            AudioSessionManager.shared.startBackgroundKeepAlive()
            browser.sendMediaCommand("play")
            isPlaying = true
        } else {
            if avPlayer.currentItem == nil {
                retryCurrentPlayback()
                return
            }
            AudioSessionManager.shared.ensureSessionActive()
            let rate: Float = (sourceKind == .radio) ? 1.0 : Float(settings.playbackSpeed)
            avPlayer.playImmediately(atRate: rate)
        }
        publishNowPlaying(enforceRemoteButtons: true)
    }

    func pause() {
        userExplicitlyPaused = true
        lastUserPauseAt = Date()
        isPlaying = false
        isInTrackTransition = false
        nativePlayWatchdogTask?.cancel()
        stopKeepAliveAfterPlayTask?.cancel()
        bgResumeCheckTask?.cancel()
        webEndWatchdogTask?.cancel()
        endTrackTransitionKeepAlive()
        AudioSessionManager.shared.stopBackgroundKeepAlive()
        if activeEngine == .webFallback {
            browser.sendMediaCommand("pause")
        } else {
            avPlayer.pause()
        }
        publishNowPlaying()
    }

    func togglePlayPause() {
        if sourceKind == .none {
            _ = startDefaultPlaybackIfIdle()
            return
        }
        if isPlaying {
            pause()
        } else {
            play()
        }
    }

    func seek(to seconds: Double) {
        guard duration.isFinite, duration > 0, seconds.isFinite else { return }
        let clamped = max(0, min(duration, seconds))
        currentTime = clamped
        playbackProgress = clamped / duration

        if activeEngine == .webFallback {
            browser.seekTo(seconds: clamped)
        } else {
            let cm = CMTime(seconds: clamped, preferredTimescale: 600)
            avPlayer.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero)
        }
        publishNowPlaying()
    }

    func enqueueNext(_ video: YouTubeVideoItem) {
        upNextQueue.removeAll { $0.id == video.id }
        upNextQueue.insert(video, at: 0)
        clearQueuedNextItems()
        preloadNextTrackIfNeeded()
        showToast("เพิ่ม \"\(video.title.prefix(26))\" เป็นเพลงถัดไปแล้ว")
    }

    // MARK: - Next / Previous / Auto-Advance (AVQueuePlayer Gapless Preload)

    private func handleTrackEnded() {
        webEndWatchdogTask?.cancel()
        let urlKey = currentTrackUrl
        if !urlKey.isEmpty && hasHandledTrackEndForUrl == urlKey {
            return
        }
        if let vid = currentVideo?.id {
            clearSavedPosition(videoId: vid)
        }
        hasHandledTrackEndForUrl = urlKey
        if sleepAtEndOfTrack {
            triggerSleepStop()
            return
        }
        // Repeat-One mode: seamlessly restart the current track!
        if settings.repeatOneEnabled && sourceKind != .radio {
            hasHandledTrackEndForUrl = ""
            if activeEngine == .webFallback {
                browser.seekTo(seconds: 0)
                browser.sendMediaCommand("play")
            } else {
                let cm = CMTime(seconds: 0, preferredTimescale: 600)
                avPlayer.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
                    Task { @MainActor in
                        guard let self, !self.userExplicitlyPaused else { return }
                        let rate = Float(self.settings.playbackSpeed)
                        self.avPlayer.playImmediately(atRate: rate)
                        self.publishNowPlaying(enforceRemoteButtons: true)
                    }
                }
            }
            return
        }
        beginTrackTransitionKeepAlive()
        playNext()
    }

    func playNext() {
        guard sourceKind != .none else { return }

        // FAST PATH (0ms Gapless on Lock Screen & CarPlay):
        // If the next YouTube track is ALREADY pre-inserted into AVQueuePlayer, advance natively with zero gap!
        if activeEngine == .nativeAVPlayer,
           sourceKind == .youtube,
           !settings.shuffleEnabled,
           let queuedItem = queuedNextItem,
           avPlayer.items().count > 1,
           avPlayer.items()[1] === queuedItem {
            userExplicitlyPaused = false
            beginTrackTransitionKeepAlive()
            avPlayer.advanceToNextItem()
            promoteQueuedNextTrack()
            return
        }

        if sourceKind == .radio {
            let list = RadioStation.presets
            if let cur = currentRadioStation, let idx = list.firstIndex(of: cur) {
                playRadioStation(list[(idx + 1) % list.count])
            } else if let first = list.first {
                playRadioStation(first)
            }
            return
        }

        if sourceKind == .localFile {
            if let dlId = currentDownloadedItemId, !downloadManager.downloadedItems.isEmpty {
                if let idx = downloadManager.downloadedItems.firstIndex(where: { $0.id == dlId }) {
                    let nextIdx = (idx + 1) % downloadManager.downloadedItems.count
                    playDownloadedItem(downloadManager.downloadedItems[nextIdx], openPlayer: false)
                    return
                }
            }
            if !localTracks.isEmpty {
                playLocalTrack(at: (currentLocalIndex + 1) % localTracks.count)
                return
            }
            return
        }

        if playlistPlaybackActive {
            let tracks = playlistStore.activePlaylist.tracks
            guard !tracks.isEmpty else { return }
            let nextIdx: Int
            if settings.shuffleEnabled && tracks.count > 1 {
                playedShuffleIndices.insert(currentTrackIndex)
                let unplayed = (0..<tracks.count).filter { !playedShuffleIndices.contains($0) }
                if let pick = unplayed.randomElement() {
                    nextIdx = pick
                } else if settings.repeatPlaylist {
                    playedShuffleIndices.removeAll()
                    let candidates = (0..<tracks.count).filter { $0 != currentTrackIndex }
                    nextIdx = candidates.randomElement() ?? 0
                } else {
                    pause()
                    return
                }
            } else {
                let candidate = currentTrackIndex + 1
                if candidate >= tracks.count {
                    guard settings.repeatPlaylist else {
                        pause()
                        return
                    }
                    nextIdx = 0
                } else {
                    nextIdx = candidate
                }
            }
            startPlaylistFrom(index: nextIdx)
            return
        }

        if !upNextQueue.isEmpty {
            let nextVideo: YouTubeVideoItem
            if settings.shuffleEnabled && upNextQueue.count > 1 {
                let idx = Int.random(in: 0..<upNextQueue.count)
                nextVideo = upNextQueue.remove(at: idx)
            } else {
                nextVideo = upNextQueue.removeFirst()
            }
            let keepQueue = (activeYouTubePlaylistTitle != nil)
            playVideo(nextVideo, fromPlaylist: false, keepExistingQueue: keepQueue)
            return
        }

        // Repeat active YouTube playlist from the beginning if repeatPlaylist is enabled
        if activeYouTubePlaylistTitle != nil, !activeYouTubePlaylistTracks.isEmpty {
            if settings.repeatPlaylist {
                var refreshed = activeYouTubePlaylistTracks
                let first = refreshed.removeFirst()
                upNextQueue = refreshed
                playVideo(first, fromPlaylist: false, keepExistingQueue: true)
            } else {
                pause()
            }
            return
        }

        // If Up-Next queue wasn't populated yet for a YouTube video, fetch related now while keeping background alive!
        if sourceKind == .youtube, let cur = currentVideo {
            beginTrackTransitionKeepAlive()
            let hideShorts = settings.hideYouTubeShorts
            let curId = cur.id
            loadTask?.cancel()
            loadTask = Task { [weak self] in
                let related = await YouTubeNativeService.fetchRelated(videoId: curId, hideShorts: hideShorts)
                await MainActor.run {
                    guard let self, !Task.isCancelled, self.currentVideo?.id == curId else { return }
                    if let first = related.first {
                        self.upNextQueue = Array(related.dropFirst())
                        self.playVideo(first, fromPlaylist: false, keepExistingQueue: false)
                    } else if self.activeEngine == .webFallback {
                        self.browser.sendMediaCommand("next")
                    } else {
                        self.isInTrackTransition = false
                        self.endTrackTransitionKeepAlive()
                        AudioSessionManager.shared.stopBackgroundKeepAlive()
                    }
                }
            }
            return
        }

        if activeEngine == .webFallback {
            beginTrackTransitionKeepAlive()
            browser.sendMediaCommand("next")
        }
    }

    func playPrevious() {
        guard sourceKind != .none else { return }

        // If >4 seconds into track and duration is known, restart current track first
        if activeEngine == .nativeAVPlayer && duration > 0 && currentTime > 4.0 && sourceKind != .radio {
            seek(to: 0)
            return
        }

        if sourceKind == .radio {
            let list = RadioStation.presets
            if let cur = currentRadioStation, let idx = list.firstIndex(of: cur) {
                playRadioStation(list[(idx - 1 + list.count) % list.count])
            }
            return
        }

        if sourceKind == .localFile {
            if let dlId = currentDownloadedItemId, !downloadManager.downloadedItems.isEmpty {
                if let idx = downloadManager.downloadedItems.firstIndex(where: { $0.id == dlId }) {
                    let prevIdx = (idx - 1 + downloadManager.downloadedItems.count) % downloadManager.downloadedItems.count
                    playDownloadedItem(downloadManager.downloadedItems[prevIdx], openPlayer: false)
                    return
                }
            }
            if !localTracks.isEmpty {
                playLocalTrack(at: (currentLocalIndex - 1 + localTracks.count) % localTracks.count)
                return
            }
            return
        }

        if playlistPlaybackActive {
            let tracks = playlistStore.activePlaylist.tracks
            guard !tracks.isEmpty else { return }
            var prevIdx = currentTrackIndex - 1
            if prevIdx < 0 {
                prevIdx = settings.repeatPlaylist ? tracks.count - 1 : 0
            }
            startPlaylistFrom(index: prevIdx)
            return
        }

        if let prevVideo = playHistoryStack.popLast() {
            // Put current video at front of upNextQueue and do NOT push it back into playHistoryStack (avoids 2-song loop!)
            if let cur = currentVideo, cur.id != prevVideo.id {
                upNextQueue.removeAll { $0.id == cur.id }
                upNextQueue.insert(cur, at: 0)
            }
            playVideo(prevVideo, fromPlaylist: false, keepExistingQueue: true, recordHistory: false, pushToHistory: false)
            return
        }

        if activeEngine == .webFallback {
            beginTrackTransitionKeepAlive()
            browser.sendMediaCommand("prev")
        }
    }

    /// Promotes the already-playing pre-queued AVQueuePlayer item into full controller state
    /// without interrupting native CoreAudio playback (0ms gapless transition on Lock Screen!).
    private func promoteQueuedNextTrack() {
        guard let nextItem = queuedNextItem,
              let nextVideo = queuedNextVideo,
              let nextStream = queuedNextStream else { return }

        let nextPlIdx = queuedNextPlaylistIndex
        queuedNextItem = nil
        queuedNextVideo = nil
        queuedNextStream = nil
        queuedNextPlaylistIndex = nil

        if let prev = currentVideo, prev.id != nextVideo.id {
            playHistoryStack.append(prev)
            if playHistoryStack.count > 30 { playHistoryStack.removeFirst() }
        }

        if let idx = nextPlIdx, playlistPlaybackActive {
            currentTrackIndex = idx
        } else if let qIdx = upNextQueue.firstIndex(where: { $0.id == nextVideo.id }) {
            upNextQueue.remove(at: qIdx)
        }

        fallbackAttemptedForVideoId = nil
        triedClientsForCurrentVideo = [nextStream.sourceClient]
        hasHandledTrackEndForUrl = ""
        userExplicitlyPaused = false
        lastUserPauseAt = .distantPast
        consecutiveBackgroundSkipCount = 0
        lastPublishedDuration = 0
        resetSponsorAndLyricsState()
        currentVideo = nextVideo
        currentStream = nextStream
        currentTrackUrl = nextVideo.watchUrl
        nowPlayingTitle = nextStream.title.isEmpty ? nextVideo.title : nextStream.title
        nowPlayingSubtitle = nextStream.channel.isEmpty ? (nextVideo.channel.isEmpty ? "YouTube" : nextVideo.channel) : nextStream.channel
        nowPlayingThumbnailUrl = nextVideo.thumbnailUrl
        currentTime = 0
        duration = nextStream.durationSeconds
        playbackProgress = 0
        isLoadingTrack = false
        isBuffering = (avPlayer.timeControlStatus != .playing)
        isPlaying = true
        isInTrackTransition = false

        historyStore.record(nextVideo)
        historyStore.updateMetadata(videoId: nextStream.videoId, title: nextStream.title, channel: nextStream.channel)
        loadArtworkImage(from: nextVideo.thumbnailUrl)
        fetchVideoExtrasIfNeeded(for: nextVideo.id)
        observePlayerItemStatus(nextItem, videoForFallback: nextVideo)

        let inBg = isAppInBackground || UIApplication.shared.applicationState != .active
        if inBg && !isPiPActive {
            activeVideoPlayerVC?.player = nil
            setCurrentItemVideoTracksEnabled(false)
        }
        AudioSessionManager.shared.ensureSessionActive()
        avPlayer.defaultRate = Float(settings.playbackSpeed)
        applyEffectiveAVPlayerVolume()
        avPlayer.isMuted = settings.isMuted
        avPlayer.play()
        if nextItem.status == .readyToPlay {
            avPlayer.playImmediately(atRate: Float(settings.playbackSpeed))
        }
        publishNowPlaying(enforceRemoteButtons: true)

        // Refresh Up-Next queue if running low, and immediately pre-queue the NEXT track into AVQueuePlayer!
        if !playlistPlaybackActive && activeYouTubePlaylistTitle == nil && upNextQueue.count < 3 {
            let hideShorts = settings.hideYouTubeShorts
            let targetId = nextVideo.id
            Task { [weak self] in
                let related = await YouTubeNativeService.fetchRelated(videoId: targetId, hideShorts: hideShorts)
                await MainActor.run {
                    guard let self, self.currentVideo?.id == targetId else { return }
                    let existingIds = Set(self.upNextQueue.map { $0.id } + [targetId])
                    let fresh = related.filter { !existingIds.contains($0.id) }
                    if !fresh.isEmpty {
                        self.upNextQueue.append(contentsOf: fresh)
                        self.preloadNextTrackIfNeeded(forceAudioOnly: self.isAppInBackground)
                    }
                }
            }
        } else if !sleepAtEndOfTrack {
            preloadNextTrackIfNeeded(forceAudioOnly: inBg)
        }
    }

    private func enqueueIntoAVQueuePlayerIfReady(
        video: YouTubeVideoItem,
        stream: ExtractedStream,
        playlistIndex: Int?,
        wantAudioOnly: Bool
    ) {
        guard activeEngine == .nativeAVPlayer,
              sourceKind == .youtube,
              !sleepAtEndOfTrack,
              !settings.repeatOneEnabled,
              !settings.shuffleEnabled,
              let currentItem = avPlayer.currentItem,
              let targetUrl = stream.preferredUrl(audioOnly: wantAudioOnly) else { return }

        // Already queued this exact video
        if queuedNextVideo?.id == video.id,
           let existingQueued = queuedNextItem,
           avPlayer.items().contains(where: { $0 === existingQueued }) {
            return
        }

        let asset = AVURLAsset(url: targetUrl, options: [AVURLAssetHTTPUserAgentKey: stream.userAgent])
        let nextItem = AVPlayerItem(asset: asset)
        nextItem.preferredForwardBufferDuration = 20
        if settings.varispeedPitchEnabled {
            nextItem.audioTimePitchAlgorithm = .varispeed
        }

        let items = avPlayer.items()
        if items.count > 1 {
            for idx in 1..<items.count {
                avPlayer.remove(items[idx])
            }
        }
        if avPlayer.canInsert(nextItem, after: currentItem) {
            avPlayer.insert(nextItem, after: currentItem)
            queuedNextItem = nextItem
            queuedNextVideo = video
            queuedNextStream = stream
            queuedNextPlaylistIndex = playlistIndex
        }
    }

    private func preloadNextTrackIfNeeded(forceAudioOnly: Bool = false) {
        guard !sleepAtEndOfTrack && !settings.repeatOneEnabled else { return }
        var nextVideo: YouTubeVideoItem? = nil
        var nextPlaylistIdx: Int? = nil

        if playlistPlaybackActive {
            let tracks = playlistStore.activePlaylist.tracks
            if !tracks.isEmpty && !settings.shuffleEnabled {
                let candidate = currentTrackIndex + 1
                let idx = candidate < tracks.count ? candidate : (settings.repeatPlaylist ? 0 : -1)
                if idx >= 0, let vid = YouTubeNativeService.extractVideoId(from: tracks[idx].url) {
                    nextVideo = YouTubeVideoItem(id: vid, title: tracks[idx].title, channel: playlistStore.activePlaylist.name)
                    nextPlaylistIdx = idx
                }
            }
        } else if !settings.shuffleEnabled, let firstUpNext = upNextQueue.first {
            nextVideo = firstUpNext
        }

        guard let targetVideo = nextVideo,
              !failedPreloadVideoIds.contains(targetVideo.id) else { return }

        let wantAudioOnly = settings.audioOnlyEco || forceAudioOnly || isAppInBackground || (UIApplication.shared.applicationState != .active)

        if let cached = preloadedStream, cached.videoId == targetVideo.id, !cached.isExpired,
           cached.preferredUrl(audioOnly: wantAudioOnly) != nil {
            enqueueIntoAVQueuePlayerIfReady(
                video: targetVideo,
                stream: cached,
                playlistIndex: nextPlaylistIdx,
                wantAudioOnly: wantAudioOnly
            )
            return
        }

        guard preloadingVideoId != targetVideo.id else { return }

        let targetId = targetVideo.id
        preloadingVideoId = targetId
        let otaClients = otaManager.loadConfig()?.innertubeClients
        Task { [weak self] in
            let extracted = await YouTubeNativeService.extractStream(
                videoId: targetId,
                otaClients: otaClients,
                preferAndroidVR: wantAudioOnly,
                requireVideo: !wantAudioOnly
            )
            await MainActor.run {
                guard let self else { return }
                if self.preloadingVideoId == targetId {
                    if let extracted {
                        self.preloadedStream = extracted
                        self.enqueueIntoAVQueuePlayerIfReady(
                            video: targetVideo,
                            stream: extracted,
                            playlistIndex: nextPlaylistIdx,
                            wantAudioOnly: wantAudioOnly
                        )
                    } else {
                        self.failedPreloadVideoIds.insert(targetId)
                        if self.failedPreloadVideoIds.count > 40 {
                            self.failedPreloadVideoIds.removeAll()
                        }
                    }
                    self.preloadingVideoId = nil
                }
            }
        }
    }

    // MARK: - Playlist Control

    func saveCurrentTrack() {
        if sourceKind == .localFile {
            showToast("ไฟล์ในเครื่อง/ออฟไลน์ไม่สามารถบันทึกลงเพลย์ลิสต์ลิงก์ได้")
            return
        }
        let url: String
        let title: String
        if let video = currentVideo {
            url = video.watchUrl
            title = nowPlayingTitle.isEmpty ? video.title : nowPlayingTitle
        } else if let station = currentRadioStation {
            url = station.streamUrl
            title = station.name
        } else if !currentTrackUrl.isEmpty {
            url = currentTrackUrl
            title = nowPlayingTitle
        } else {
            showToast("ยังไม่ได้เปิดเพลงเพื่อบันทึก")
            return
        }

        let added = playlistStore.addTrack(title: title, url: url)
        showToast(added ? "บันทึกเข้า \"\(playlistStore.activePlaylist.name)\" แล้ว!" : "มีเพลงนี้ในลิสต์แล้ว")
    }

    func saveVideoToActivePlaylist(_ video: YouTubeVideoItem) {
        let added = playlistStore.addTrack(title: video.title, url: video.watchUrl)
        showToast(added ? "บันทึกเข้า \"\(playlistStore.activePlaylist.name)\" แล้ว!" : "มีเพลงนี้ในลิสต์แล้ว")
    }

    func startPlaylistFrom(index: Int) {
        let tracks = playlistStore.activePlaylist.tracks
        guard !tracks.isEmpty else { return }
        let idx = max(0, min(tracks.count - 1, index))
        currentTrackIndex = idx
        playlistPlaybackActive = true
        let track = tracks[idx]
        playUrl(track.url, title: track.title, fromPlaylist: true)
    }

    func removePlaylistTracks(at offsets: IndexSet) {
        let tracks = playlistStore.activePlaylist.tracks
        let currentId: UUID? = (currentTrackIndex >= 0 && currentTrackIndex < tracks.count)
            ? tracks[currentTrackIndex].id
            : nil
        playlistStore.removeTracks(at: offsets)
        syncCurrentTrackIndex(for: currentId)
    }

    func movePlaylistTracks(from source: IndexSet, to destination: Int) {
        let tracks = playlistStore.activePlaylist.tracks
        let currentId: UUID? = (currentTrackIndex >= 0 && currentTrackIndex < tracks.count)
            ? tracks[currentTrackIndex].id
            : nil
        playlistStore.moveTracks(from: source, to: destination)
        syncCurrentTrackIndex(for: currentId)
    }

    private func syncCurrentTrackIndex(for trackId: UUID?) {
        guard let trackId else { return }
        let updated = playlistStore.activePlaylist.tracks
        if let newIdx = updated.firstIndex(where: { $0.id == trackId }) {
            currentTrackIndex = newIdx
        } else {
            resetPlaylistPlaybackState()
        }
    }

    // MARK: - Audio-Only <-> Video HD, Speed, Volume, Sleep Timer, Cache, OTA

    func toggleAudioOnly() {
        settings.audioOnlyEco.toggle()
        avPlayer.preventsDisplaySleepDuringVideoPlayback = !settings.audioOnlyEco
        browser.pushEcoConfigToPage()
        browser.reinstallUserScripts()

        if sourceKind == .youtube, let video = currentVideo {
            let resumeAt = currentTime
            let shouldPlay = isPlaying && !userExplicitlyPaused
            if let stream = currentStream,
               !stream.isExpired,
               let targetUrl = stream.preferredUrl(audioOnly: settings.audioOnlyEco) {
                startNativeStream(stream: stream, url: targetUrl, seekTo: resumeAt, autoPlay: shouldPlay)
            } else if !settings.audioOnlyEco && activeEngine == .nativeAVPlayer {
                fallbackToWebView(for: video)
            }
        }

        showToast(settings.audioOnlyEco ? "โหมด Audio-Only (ประหยัดแบตสูงสุด)" : "โหมดวิดีโอ HD (ไม่มีโฆษณา)")
    }

    func enterFullscreenVideo() {
        guard canUseVideoPresentation else {
            showToast("เปิดวิดีโอก่อนเพื่อใช้งานเต็มจอ HD")
            return
        }
        if settings.audioOnlyEco && sourceKind == .youtube {
            toggleAudioOnly()
        }
        if activeEngine == .webFallback {
            showFullPlayer = true
            browser.enterFullscreenVideo()
        } else {
            showFullPlayer = true
            requestNativeFullscreen = true
        }
    }

    func togglePiP() {
        guard canUseVideoPresentation else {
            showToast("เปิดวิดีโอก่อนเพื่อใช้งานจอลอย PiP")
            return
        }
        if settings.audioOnlyEco && sourceKind == .youtube {
            toggleAudioOnly()
        }
        if activeEngine == .webFallback {
            showFullPlayer = true
            browser.togglePiP()
        } else {
            showFullPlayer = true
            showToast("แตะไอคอน PiP มุมซ้ายบนของวิดีโอ หรือปัดออกหน้าโฮมได้เลย")
        }
    }

    func setPlaybackSpeed(_ rate: Double) {
        let clamped = max(0.5, min(2.0, (rate * 20).rounded() / 20))
        settings.playbackSpeed = clamped
        avPlayer.defaultRate = Float(clamped)
        if activeEngine == .nativeAVPlayer && isPlaying && sourceKind != .radio {
            avPlayer.rate = Float(clamped)
        }
        browser.setPlaybackSpeed(clamped)
        publishNowPlaying()
    }

    private func applyEffectiveAVPlayerVolume() {
        // In GameMix mode, adjust app-only avPlayer volume so game audio is untouched.
        // In LockCtrl mode, keep avPlayer at 1.0 and control exact 1% system volume (no quadratic drop!).
        avPlayer.volume = settings.mixWithGames
            ? Float(max(0, min(100, settings.musicVolume))) / 100.0
            : 1.0
    }

    func setVolumeExact(_ percent: Int) {
        let clamped = max(0, min(100, percent))
        settings.musicVolume = clamped
        if clamped > 0 && settings.isMuted {
            settings.isMuted = false
            avPlayer.isMuted = false
            browser.syncMuteStateToPage()
        }
        applyEffectiveAVPlayerVolume()
        if !settings.mixWithGames {
            AudioSessionManager.shared.setFineSystemVolume(percent: clamped)
        }
        browser.syncVolumeToPage(settings.mixWithGames ? clamped : 100)
    }

    func toggleMute() {
        settings.isMuted.toggle()
        avPlayer.isMuted = settings.isMuted
        browser.syncMuteStateToPage()
    }

    func toggleMixWithGames() {
        settings.mixWithGames.toggle()
        AudioSessionManager.shared.configure(mixWithGames: settings.mixWithGames, activate: sourceKind != .none)
        applyEffectiveAVPlayerVolume()
        showToast(settings.mixWithGames ? "GameMix: ปรับเสียงเพลงแยกจากเกม" : "LockCtrl: คุมเต็มรูปแบบบนหน้าจอล็อก")
    }

    func toggleAdBlock() {
        browser.toggleAdBlock()
    }

    func toggleHideShorts() {
        settings.hideYouTubeShorts.toggle()
        settings.markCustomShieldLevelIfNeeded()
        browser.applyShieldChanges()
    }

    func setUserAgentMode(_ mode: String) {
        browser.setUserAgentMode(mode)
    }

    func setSleepTimer(minutes: Int) {
        cancelSleepTimer()
        guard minutes > 0 else { return }
        sleepSelectedMinutes = minutes
        let end = Date().addingTimeInterval(TimeInterval(minutes * 60))
        sleepEndDate = end
        sleepRemainingSeconds = minutes * 60
        sleepAtEndOfTrack = false
        showToast("ปิดเพลงใน \(minutes) นาที")

        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let targetEnd = self.sleepEndDate else { return }
                let rem = Int(ceil(targetEnd.timeIntervalSinceNow))
                if rem <= 0 {
                    self.triggerSleepStop()
                } else {
                    self.sleepRemainingSeconds = rem
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        sleepTimer = timer
    }

    func setSleepAtEndOfTrack() {
        cancelSleepTimer()
        sleepAtEndOfTrack = true
        clearQueuedNextItems()
        showToast("จะหยุดเมื่อจบเพลงนี้")
    }

    func cancelSleepTimer() {
        sleepTimer?.invalidate()
        sleepTimer = nil
        sleepEndDate = nil
        sleepSelectedMinutes = nil
        sleepRemainingSeconds = nil
        sleepAtEndOfTrack = false
    }

    private func triggerSleepStop() {
        cancelSleepTimer()
        loadTask?.cancel()
        playlistPlaybackActive = false
        pause()
        showToast("หมดเวลา — หยุดเพลงแล้ว")
    }

    func cleanCache() {
        preloadedStream = nil
        preloadingVideoId = nil
        failedPreloadVideoIds.removeAll()
        URLCache.shared.removeAllCachedResponses()
        browser.cleanCache()
        showToast("ล้างแคช & คืน RAM แล้ว!")
    }

    func syncOTAAndReload() async {
        await browser.syncOTAAndReload()
        preloadedStream = nil
        failedPreloadVideoIds.removeAll()
        showToast(otaManager.statusMessage ?? "อัปเดต OTA สำเร็จ!")
    }

    // MARK: - Lock Screen & CarPlay Artwork & Metadata

    private func publishNowPlaying(enforceRemoteButtons: Bool = false) {
        let isLive = (sourceKind == .radio) || (currentVideo?.isLive ?? false) || (currentStream?.isLive ?? false)
        let rate = (sourceKind == .radio) ? 1.0 : settings.playbackSpeed
        if duration > 0 && duration.isFinite {
            lastPublishedDuration = duration
        }

        let albumTitle: String
        var queueIndex: Int? = nil
        var queueCount: Int? = nil

        if playlistPlaybackActive {
            let tracks = playlistStore.activePlaylist.tracks
            albumTitle = playlistStore.activePlaylist.name
            if !tracks.isEmpty && currentTrackIndex >= 0 && currentTrackIndex < tracks.count {
                queueIndex = currentTrackIndex
                queueCount = tracks.count
            }
        } else if let ytPl = activeYouTubePlaylistTitle, !ytPl.isEmpty {
            albumTitle = ytPl
            if !activeYouTubePlaylistTracks.isEmpty {
                queueCount = activeYouTubePlaylistTracks.count
                if let vid = currentVideo?.id,
                   let idx = activeYouTubePlaylistTracks.firstIndex(where: { $0.id == vid }) {
                    queueIndex = idx
                }
            }
        } else if sourceKind == .radio {
            albumTitle = "KONG_TUBE Radio 24 ชม."
            let presets = RadioStation.presets
            if let cur = currentRadioStation, let idx = presets.firstIndex(of: cur) {
                queueIndex = idx
                queueCount = presets.count
            }
        } else if sourceKind == .localFile {
            if let dlId = currentDownloadedItemId {
                albumTitle = "KONG_TUBE Offline"
                let items = downloadManager.downloadedItems
                if let idx = items.firstIndex(where: { $0.id == dlId }) {
                    queueIndex = idx
                    queueCount = items.count
                }
            } else {
                albumTitle = "KONG_TUBE Local Audio"
                if !localTracks.isEmpty && currentLocalIndex >= 0 {
                    queueIndex = currentLocalIndex
                    queueCount = localTracks.count
                }
            }
        } else {
            albumTitle = "KONG_TUBE"
            if !upNextQueue.isEmpty {
                queueIndex = 0
                queueCount = upNextQueue.count + 1
            }
        }

        let effectiveIsPlaying = isPlaying || (isInTrackTransition && !userExplicitlyPaused)

        AudioSessionManager.shared.updateNowPlaying(
            title: nowPlayingTitle,
            artist: nowPlayingSubtitle,
            albumTitle: albumTitle,
            isPlaying: effectiveIsPlaying,
            duration: duration,
            elapsed: currentTime,
            playbackRate: rate,
            isLive: isLive,
            artwork: currentArtworkImage,
            queueIndex: queueIndex,
            queueCount: queueCount,
            shuffleEnabled: settings.shuffleEnabled,
            repeatEnabled: settings.repeatPlaylist,
            isLiked: isCurrentTrackSaved,
            enforceRemoteButtons: enforceRemoteButtons
        )
    }

    private func loadArtworkImage(from urlString: String) {
        artworkTask?.cancel()
        currentArtworkImage = nil
        guard let url = URL(string: urlString),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { return }
        artworkTask = Task { [weak self] in
            let image: UIImage? = await Task.detached(priority: .utility) {
                guard let (data, resp) = try? await URLSession.shared.data(from: url),
                      let http = resp as? HTTPURLResponse,
                      (200...299).contains(http.statusCode) else { return nil }
                return UIImage(data: data)
            }.value
            await MainActor.run {
                guard let self, !Task.isCancelled, let image else { return }
                self.currentArtworkImage = image
                self.publishNowPlaying()
            }
        }
    }

    /// Reads embedded cover artwork directly from a local/downloaded `.m4a`/`.mp4` (100% offline),
    /// falling back to a remote thumbnail URL when available.
    private func loadEmbeddedOrRemoteArtwork(fileURL: URL, remoteUrlString: String?) {
        artworkTask?.cancel()
        currentArtworkImage = nil
        artworkTask = Task { [weak self] in
            if let embedded = await DownloadManager.extractEmbeddedArtwork(from: fileURL) {
                await MainActor.run {
                    guard let self, !Task.isCancelled else { return }
                    self.currentArtworkImage = embedded
                    self.publishNowPlaying()
                }
                return
            }
            if let remote = remoteUrlString, !remote.isEmpty {
                await MainActor.run {
                    guard let self, !Task.isCancelled else { return }
                    self.loadArtworkImage(from: remote)
                }
            }
        }
    }

    // MARK: - SponsorBlock, Return YouTube Dislike, Lyrics, A-B Loop, Repeat-1, Pitch & Cover Art

    private func resetSponsorAndLyricsState() {
        sponsorTask?.cancel()
        sponsorUndoHideTask?.cancel()
        voteStatsTask?.cancel()
        lyricsTask?.cancel()
        sponsorSegments = []
        skippedSegmentIds = []
        lastSkippedSegment = nil
        currentVoteStats = nil
        currentLyrics = nil
        isLoadingLyrics = false
        lyricsErrorMessage = nil
        loopPointA = nil
        loopPointB = nil
    }

    private func fetchVideoExtrasIfNeeded(for videoId: String) {
        sponsorTask?.cancel()
        voteStatsTask?.cancel()

        if settings.sponsorBlockEnabled {
            let includeNonMusic = settings.sponsorSkipNonMusic
            sponsorTask = Task { [weak self] in
                let segments = await SponsorBlockService.fetchSegments(
                    videoId: videoId,
                    includeNonMusic: includeNonMusic
                )
                await MainActor.run {
                    guard let self, !Task.isCancelled, self.currentVideo?.id == videoId else { return }
                    self.sponsorSegments = segments
                }
            }
        }

        if settings.returnDislikeEnabled {
            voteStatsTask = Task { [weak self] in
                let stats = await VideoStatsService.fetchVotes(videoId: videoId)
                await MainActor.run {
                    guard let self, !Task.isCancelled, self.currentVideo?.id == videoId else { return }
                    self.currentVoteStats = stats
                }
            }
        }
    }

    private func checkAndSkipSponsorSegment(at sec: Double) {
        guard settings.sponsorBlockEnabled,
              sourceKind == .youtube,
              !sponsorSegments.isEmpty else { return }
        guard let seg = sponsorSegments.first(where: {
            !skippedSegmentIds.contains($0.id) && sec >= $0.startTime && sec < ($0.endTime - 0.5)
        }) else { return }

        skippedSegmentIds.insert(seg.id)
        lastSkippedSegment = seg
        let target = (duration > 0) ? min(duration - 0.2, seg.endTime) : seg.endTime
        seek(to: max(0, target))
        showToast("ข้าม\(seg.thaiCategoryLabel)แล้ว")

        sponsorUndoHideTask?.cancel()
        sponsorUndoHideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 12_000_000_000)
            guard let self, !Task.isCancelled else { return }
            if self.lastSkippedSegment?.id == seg.id {
                self.lastSkippedSegment = nil
            }
        }
    }

    func undoLastSponsorSkip() {
        guard let seg = lastSkippedSegment else { return }
        sponsorUndoHideTask?.cancel()
        skippedSegmentIds.insert(seg.id)
        lastSkippedSegment = nil
        seek(to: seg.startTime)
        showToast("ย้อนกลับไปดู\(seg.thaiCategoryLabel)")
    }

    func loadLyricsForCurrentTrack(force: Bool = false) {
        guard sourceKind != .none, sourceKind != .radio else {
            lyricsErrorMessage = "วิทยุสดไม่รองรับเนื้อเพลง"
            return
        }
        if !force && (currentLyrics != nil || isLoadingLyrics) {
            return
        }
        lyricsTask?.cancel()
        let targetUrl = currentTrackUrl
        let rawTitle = nowPlayingTitle
        let rawArtist = currentStream?.channel ?? currentVideo?.channel ?? ""
        let targetDur = duration

        isLoadingLyrics = true
        lyricsErrorMessage = nil
        if force {
            currentLyrics = nil
        }

        lyricsTask = Task { [weak self] in
            let fetched = await LyricsService.fetchLyrics(
                title: rawTitle,
                artist: rawArtist,
                durationSeconds: targetDur
            )
            await MainActor.run {
                guard let self, !Task.isCancelled, self.currentTrackUrl == targetUrl else { return }
                self.isLoadingLyrics = false
                if let fetched {
                    self.currentLyrics = fetched
                    self.lyricsErrorMessage = nil
                } else {
                    self.currentLyrics = nil
                    self.lyricsErrorMessage = "ไม่พบเนื้อเพลงสำหรับเพลงนี้"
                }
            }
        }
    }

    func saveCurrentCoverToPhotos() {
        if let img = currentArtworkImage {
            persistImageToPhotos(img)
            return
        }
        guard let thumb = nowPlayingThumbnailUrl, let url = URL(string: thumb) else {
            showToast("เพลงนี้ไม่มีภาพปกให้บันทึก")
            return
        }
        showToast("กำลังโหลดภาพปกความละเอียดสูง...")
        Task { [weak self] in
            let loaded: UIImage? = await Task.detached(priority: .userInitiated) {
                guard let (data, resp) = try? await URLSession.shared.data(from: url),
                      let http = resp as? HTTPURLResponse,
                      (200...299).contains(http.statusCode) else { return nil }
                return UIImage(data: data)
            }.value
            await MainActor.run {
                guard let self else { return }
                if let img = loaded {
                    self.currentArtworkImage = img
                    self.persistImageToPhotos(img)
                } else {
                    self.showToast("ดาวน์โหลดภาพปกไม่สำเร็จ")
                }
            }
        }
    }

    private func persistImageToPhotos(_ image: UIImage) {
        let helper = PhotoSaveHelper { [weak self] error in
            Task { @MainActor in
                guard let self else { return }
                self.photoSaver = nil
                if error == nil {
                    self.showToast("บันทึกภาพปกเข้าอัลบั้มรูปแล้ว!")
                } else {
                    self.showToast("บันทึกไม่ได้ กรุณาอนุญาตสิทธิ์อัลบั้มรูปในตั้งค่า iPhone")
                }
            }
        }
        self.photoSaver = helper
        UIImageWriteToSavedPhotosAlbum(
            image,
            helper,
            #selector(PhotoSaveHelper.saveCompleted(_:didFinishSavingWithError:contextInfo:)),
            nil
        )
    }

    // MARK: - 3-State Repeat (Off -> All -> Repeat 1), A-B Loop, Pitch & Position Memory

    func cycleRepeatMode() {
        if !settings.repeatPlaylist && !settings.repeatOneEnabled {
            settings.repeatPlaylist = true
            settings.repeatOneEnabled = false
            showToast("เล่นซ้ำทั้งลิสต์ (Repeat All)")
        } else if settings.repeatPlaylist && !settings.repeatOneEnabled {
            settings.repeatPlaylist = true
            settings.repeatOneEnabled = true
            clearQueuedNextItems()
            showToast("เล่นซ้ำเพลงนี้เพลงเดียว (Repeat 1)")
        } else {
            settings.repeatPlaylist = false
            settings.repeatOneEnabled = false
            showToast("ปิดการเล่นซ้ำ")
        }
        publishNowPlaying()
    }

    func toggleVarispeedPitch() {
        settings.varispeedPitchEnabled.toggle()
        let algo: AVAudioTimePitchAlgorithm = settings.varispeedPitchEnabled ? .varispeed : .timeDomain
        avPlayer.currentItem?.audioTimePitchAlgorithm = algo
        queuedNextItem?.audioTimePitchAlgorithm = algo
        showToast(settings.varispeedPitchEnabled
            ? "โหมดเสียงเปลี่ยนตามสปีด (Slowed / Nightcore)"
            : "โหมดเสียงคมชัดปกติ (คงคีย์เดิม)")
    }

    func setLoopPointA() {
        guard duration > 2 else { return }
        loopPointA = currentTime
        if let b = loopPointB, b <= currentTime + 1.0 {
            loopPointB = nil
        }
        showToast("ตั้งจุดเริ่มวน A (\(Self.mmss(currentTime)))")
    }

    func setLoopPointB() {
        guard duration > 2 else { return }
        let start = loopPointA ?? 0
        guard currentTime > start + 1.0 else {
            showToast("จุด B ต้องอยู่หลังจุด A อย่างน้อย 1 วินาที")
            return
        }
        if loopPointA == nil { loopPointA = 0 }
        loopPointB = currentTime
        showToast("วนซ้ำท่อน \(Self.mmss(start)) ↔ \(Self.mmss(currentTime))")
    }

    func clearABLoop() {
        loopPointA = nil
        loopPointB = nil
        showToast("ปิดการวนซ้ำ A-B แล้ว")
    }

    func applyScreenSleepSetting() {
        UIApplication.shared.isIdleTimerDisabled = settings.preventScreenSleep
    }

    func downloadActivePlaylistAudio() {
        let tracks = playlistStore.activePlaylist.tracks
        let videos: [YouTubeVideoItem] = tracks.compactMap { t in
            guard let vid = YouTubeNativeService.extractVideoId(from: t.url) else { return nil }
            return YouTubeVideoItem(id: vid, title: t.title, channel: playlistStore.activePlaylist.name)
        }
        guard !videos.isEmpty else {
            showToast("ไม่พบเพลง YouTube ในเพลย์ลิสต์นี้")
            return
        }
        let batch = Array(videos.prefix(25))
        let ota = otaManager.loadConfig()?.innertubeClients
        let useWeb = settings.useWebSessionForYouTube
        for v in batch {
            downloadManager.downloadYouTubeAudio(video: v, otaClients: ota, useWebSession: useWeb)
        }
        showToast("เริ่มดาวน์โหลด \(batch.count) เพลง (M4A พร้อมปก)")
    }

    func downloadActiveYouTubePlaylistAudio() {
        let source = activeYouTubePlaylistTracks.isEmpty ? upNextQueue : activeYouTubePlaylistTracks
        let batch = Array(source.prefix(25))
        guard !batch.isEmpty else {
            showToast("ไม่มีรายการเพลงให้ดาวน์โหลด")
            return
        }
        let ota = otaManager.loadConfig()?.innertubeClients
        let useWeb = settings.useWebSessionForYouTube
        for v in batch {
            downloadManager.downloadYouTubeAudio(video: v, otaClients: ota, useWebSession: useWeb)
        }
        showToast("เริ่มดาวน์โหลด \(batch.count) เพลง (M4A พร้อมปก)")
    }

    private func checkABLoopAndPosition(at sec: Double, duration dur: Double) {
        if let a = loopPointA, let b = loopPointB, b > a + 1.0, sec >= b {
            seek(to: a)
            return
        }
        guard settings.rememberPlaybackPosition,
              sourceKind == .youtube,
              let vid = currentVideo?.id,
              dur >= 300,
              Date().timeIntervalSince(lastSavedPosAt) >= 5.0 else { return }
        lastSavedPosAt = Date()
        if sec >= 15 && sec < (dur - 20) {
            savePosition(videoId: vid, seconds: sec)
        } else if sec >= (dur - 20) {
            clearSavedPosition(videoId: vid)
        }
    }

    private func savedPositionIfEligible(videoId: String, duration dur: Double, isLive: Bool) -> Double {
        guard settings.rememberPlaybackPosition, !isLive, dur >= 300 else { return 0 }
        let dict = (UserDefaults.standard.dictionary(forKey: "lt_savedPositions") as? [String: Double]) ?? [:]
        guard let pos = dict[videoId], pos >= 15, pos < (dur - 20) else { return 0 }
        return pos
    }

    private func savePosition(videoId: String, seconds: Double) {
        var dict = (UserDefaults.standard.dictionary(forKey: "lt_savedPositions") as? [String: Double]) ?? [:]
        dict[videoId] = seconds
        if dict.count > 60 {
            let trimmed = Array(dict.keys.prefix(dict.count - 50))
            for k in trimmed { dict.removeValue(forKey: k) }
        }
        UserDefaults.standard.set(dict, forKey: "lt_savedPositions")
    }

    private func clearSavedPosition(videoId: String) {
        guard var dict = UserDefaults.standard.dictionary(forKey: "lt_savedPositions") as? [String: Double],
              dict.removeValue(forKey: videoId) != nil else { return }
        UserDefaults.standard.set(dict, forKey: "lt_savedPositions")
    }

    private static func mmss(_ sec: Double) -> String {
        let total = max(0, Int(sec))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    /// Expose read-only background state for NativeVideoPlayerView
    var shouldDetachVideoLayerForBackground: Bool {
        isAppInBackground && !isPiPActive
    }
}

private final class PhotoSaveHelper: NSObject {
    private let completion: (Error?) -> Void

    init(completion: @escaping (Error?) -> Void) {
        self.completion = completion
    }

    @objc func saveCompleted(_ image: UIImage, didFinishSavingWithError error: Error?, contextInfo: UnsafeRawPointer?) {
        completion(error)
    }
}

// MARK: - Native AVPlayerViewController Wrapper (Video HD + Native PiP + Background Audio Safe)

struct NativeVideoPlayerView: UIViewControllerRepresentable {
    let player: AVPlayer
    weak var controller: NativePlayerController?

    final class Coordinator: NSObject, AVPlayerViewControllerDelegate {
        weak var controller: NativePlayerController?

        init(controller: NativePlayerController?) {
            self.controller = controller
        }

        func playerViewControllerWillStartPictureInPicture(_ playerViewController: AVPlayerViewController) {
            Task { @MainActor in
                self.controller?.isPiPActive = true
            }
        }

        func playerViewControllerDidStopPictureInPicture(_ playerViewController: AVPlayerViewController) {
            Task { @MainActor in
                self.controller?.isPiPActive = false
            }
        }

        func playerViewController(_ playerViewController: AVPlayerViewController, failedToStartPictureInPictureWithError error: Error) {
            Task { @MainActor in
                self.controller?.isPiPActive = false
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(controller: controller)
    }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let vc = AVPlayerViewController()
        vc.delegate = context.coordinator
        vc.allowsPictureInPicturePlayback = true
        vc.canStartPictureInPictureAutomaticallyFromInline = true
        vc.updatesNowPlayingInfoCenter = false // Managed centrally by AudioSessionManager
        vc.showsPlaybackControls = true
        vc.videoGravity = .resizeAspect
        if controller?.shouldDetachVideoLayerForBackground != true {
            vc.player = player
        }
        controller?.activeVideoPlayerVC = vc
        return vc
    }

    func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {
        context.coordinator.controller = controller
        controller?.activeVideoPlayerVC = uiViewController
        if controller?.shouldDetachVideoLayerForBackground == true {
            if uiViewController.player != nil {
                uiViewController.player = nil
            }
        } else if uiViewController.player !== player {
            uiViewController.player = player
        }
    }

    static func dismantleUIViewController(_ uiViewController: AVPlayerViewController, coordinator: Coordinator) {
        if coordinator.controller?.activeVideoPlayerVC === uiViewController {
            coordinator.controller?.activeVideoPlayerVC = nil
        }
    }
}
