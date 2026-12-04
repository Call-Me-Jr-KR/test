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
    let avPlayer: AVPlayer

    @Published var activeEngine: PlaybackEngine = .nativeAVPlayer
    @Published var sourceKind: PlaybackSourceKind = .none
    @Published var isPlayingOfflineVideo: Bool = false
    @Published var currentVideo: YouTubeVideoItem? = nil
    @Published var currentStream: ExtractedStream? = nil
    @Published var currentRadioStation: RadioStation? = nil
    @Published var localTracks: [LocalAudioTrack] = []
    @Published var currentLocalIndex: Int = -1
    @Published var currentTrackUrl: String = ""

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

    // Playlist playback state
    @Published var playlistPlaybackActive: Bool = false
    @Published var currentTrackIndex: Int = -1

    // Sleep Timer state
    @Published var sleepRemainingSeconds: Int? = nil
    @Published var sleepSelectedMinutes: Int? = nil
    @Published var sleepAtEndOfTrack: Bool = false
    private var sleepTimer: Timer? = nil

    // UI overlays & alerts
    @Published var toastMessage: String? = nil
    @Published var showFullPlayer: Bool = false
    @Published var requestNativeFullscreen: Bool = false

    // Stream cache for instant <0.3s next-track transitions
    private var preloadedStream: ExtractedStream? = nil
    private var preloadingVideoId: String? = nil
    private var loadTask: Task<Void, Never>? = nil
    private var artworkTask: Task<Void, Never>? = nil
    private var currentArtworkImage: UIImage? = nil
    private var timeObserverToken: Any? = nil
    private var itemStatusObservation: NSKeyValueObservation? = nil
    private var playerControlObservation: NSKeyValueObservation? = nil
    private var itemEndedObserver: NSObjectProtocol? = nil
    private var fallbackAttemptedForVideoId: String? = nil
    private var userExplicitlyPaused: Bool = false
    private var lastUserPauseAt: Date = .distantPast
    private var transitionBgTaskId: UIBackgroundTaskIdentifier = .invalid
    private var currentDownloadedItemId: String? = nil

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
            if sourceKind == .radio { return "Radio Native" }
            if sourceKind == .localFile { return "Local Audio" }
            return settings.audioOnlyEco ? "AVPlayer • Audio" : "AVPlayer • HD"
        case .webFallback:
            return "Web Fallback • Shield"
        }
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

        let player = AVPlayer()
        player.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
        player.allowsExternalPlayback = true
        player.automaticallyWaitsToMinimizeStalling = true
        player.defaultRate = Float(settings.playbackSpeed)
        player.volume = Float(max(0, min(100, settings.musicVolume))) / 100.0
        player.isMuted = settings.isMuted
        self.avPlayer = player

        setupAudioSessionCallbacks()
        setupAVPlayerObservers()
        setupWebFallbackCallbacks()
        downloadManager.onStatusToast = { [weak self] msg in
            self?.showToast(msg)
        }
    }

    // MARK: - Setup Observers & Callbacks

    private func setupAudioSessionCallbacks() {
        let audio = AudioSessionManager.shared
        audio.configure(mixWithGames: settings.mixWithGames)
        audio.onPlay = { [weak self] in self?.play() }
        audio.onPause = { [weak self] in self?.pause() }
        audio.onPlayPause = { [weak self] in self?.togglePlayPause() }
        audio.onNext = { [weak self] in self?.playNext() }
        audio.onPrevious = { [weak self] in self?.playPrevious() }
        audio.onSeek = { [weak self] seconds in self?.seek(to: seconds) }
        audio.onInterruptionEndedResume = { [weak self] in
            guard let self else { return }
            if !self.userExplicitlyPaused && self.sourceKind != .none {
                self.play()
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
            self.isPlaying = playing
            self.playbackProgress = progress
            self.duration = dur
            self.currentTime = elapsed
            if playing {
                self.endTrackTransitionKeepAlive()
                if progress >= 0.65 {
                    self.preloadNextTrackIfNeeded()
                }
            }
            AudioSessionManager.shared.updateNowPlaying(
                title: self.nowPlayingTitle,
                artist: self.nowPlayingSubtitle,
                isPlaying: playing,
                duration: dur,
                elapsed: elapsed,
                artwork: self.currentArtworkImage
            )
        }
        browser.onWebTrackEnded = { [weak self] in
            guard let self, self.activeEngine == .webFallback else { return }
            self.handleTrackEnded()
        }
        browser.onWebRemoteCommand = { [weak self] cmd in
            guard let self else { return }
            switch cmd {
            case "play": self.play()
            case "pause": self.pause()
            case "next": self.playNext()
            case "prev": self.playPrevious()
            default: break
            }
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

                if let item = self.avPlayer.currentItem {
                    let dur = CMTimeGetSeconds(item.duration)
                    if dur.isFinite && dur > 0 {
                        self.duration = dur
                        self.playbackProgress = max(0, min(1, sec / dur))
                        if self.playbackProgress >= 0.65 {
                            self.preloadNextTrackIfNeeded()
                        }
                    } else if let streamDur = self.currentStream?.durationSeconds, streamDur > 0 {
                        self.duration = streamDur
                        self.playbackProgress = max(0, min(1, sec / streamDur))
                    } else {
                        self.duration = 0
                        self.playbackProgress = 0
                    }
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
                    self.endTrackTransitionKeepAlive()
                    AudioSessionManager.shared.startBackgroundKeepAlive()
                    self.publishNowPlaying()
                case .waitingToPlayAtSpecifiedRate:
                    self.isBuffering = true
                case .paused:
                    self.isPlaying = false
                    self.isBuffering = false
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
                guard let endedItem = notification.object as? AVPlayerItem,
                      endedItem === self.avPlayer.currentItem else { return }
                self.handleTrackEnded()
            }
        }
    }

    // MARK: - Toast Helper

    func showToast(_ message: String) {
        toastMessage = message
        Task {
            try? await Task.sleep(nanoseconds: 1_800_000_000)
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
        openPlayer: Bool = false
    ) {
        if let pid = video.playlistId, !pid.isEmpty {
            playYouTubePlaylist(playlistId: pid, title: video.title, openPlayer: openPlayer)
            return
        }

        loadTask?.cancel()
        if !fromPlaylist {
            playlistPlaybackActive = false
        }
        if !keepExistingQueue {
            activeYouTubePlaylistTitle = nil
            activeYouTubePlaylistTracks = []
        }
        if let prev = currentVideo, prev.id != video.id {
            playHistoryStack.append(prev)
            if playHistoryStack.count > 30 { playHistoryStack.removeFirst() }
        }

        fallbackAttemptedForVideoId = nil
        userExplicitlyPaused = false
        lastUserPauseAt = .distantPast
        currentDownloadedItemId = nil
        isPlayingOfflineVideo = false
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
        beginTrackTransitionKeepAlive()
        publishNowPlaying()

        // Always fetch Up-Next related videos in background (for BOTH AVPlayer and Web Fallback!)
        // so Lock Screen auto-next always has a queue ready when the current track finishes.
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

        loadTask = Task { [weak self] in
            guard let self else { return }

            // 1. Check preloaded stream cache first for instant <0.3s transition!
            var extracted: ExtractedStream? = nil
            if let cached = self.preloadedStream, cached.videoId == video.id {
                extracted = cached
                self.preloadedStream = nil
            } else {
                extracted = await YouTubeNativeService.extractStream(
                    videoId: video.id,
                    otaClients: otaClients
                )
            }

            guard !Task.isCancelled else { return }

            if let stream = extracted, let targetUrl = stream.preferredUrl(audioOnly: self.settings.audioOnlyEco) {
                self.startNativeStream(stream: stream, url: targetUrl, seekTo: 0)
            } else {
                // Automatic seamless fallback to WKWebView + KONG SHIELD if YouTube blocks direct extraction
                self.fallbackToWebView(for: video)
            }
        }
    }

    private func startNativeStream(stream: ExtractedStream, url: URL, seekTo seconds: Double) {
        browser.stopAndIdle()
        activeEngine = .nativeAVPlayer
        currentStream = stream

        if !stream.title.isEmpty {
            nowPlayingTitle = stream.title
        }
        if !stream.channel.isEmpty {
            nowPlayingSubtitle = stream.channel
        }
        if stream.durationSeconds > 0 {
            duration = stream.durationSeconds
        }

        let asset = AVURLAsset(url: url, options: [AVURLAssetHTTPUserAgentKey: stream.userAgent])
        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = 20

        observePlayerItemStatus(item, videoForFallback: currentVideo)

        AudioSessionManager.shared.startBackgroundKeepAlive()
        avPlayer.replaceCurrentItem(with: item)
        avPlayer.defaultRate = Float(settings.playbackSpeed)
        avPlayer.volume = Float(max(0, min(100, settings.musicVolume))) / 100.0
        avPlayer.isMuted = settings.isMuted
        avPlayer.preventsDisplaySleepDuringVideoPlayback = !settings.audioOnlyEco

        if seconds > 1.0 && !stream.isLive {
            let cm = CMTime(seconds: seconds, preferredTimescale: 600)
            avPlayer.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
                Task { @MainActor in
                    self?.avPlayer.playImmediately(atRate: Float(self?.settings.playbackSpeed ?? 1.0))
                }
            }
        } else {
            avPlayer.playImmediately(atRate: Float(settings.playbackSpeed))
        }
        publishNowPlaying()
    }

    private func observePlayerItemStatus(_ item: AVPlayerItem, videoForFallback: YouTubeVideoItem?) {
        itemStatusObservation?.invalidate()
        itemStatusObservation = item.observe(\.status, options: [.new]) { [weak self] observed, _ in
            Task { @MainActor in
                guard let self, self.activeEngine == .nativeAVPlayer else { return }
                if observed.status == .failed {
                    if let video = videoForFallback, self.fallbackAttemptedForVideoId != video.id {
                        self.fallbackAttemptedForVideoId = video.id
                        self.fallbackToWebView(for: video)
                    } else {
                        self.isLoadingTrack = false
                        self.isBuffering = false
                        self.showToast("เล่นสตรีมนี้ไม่สำเร็จ")
                    }
                } else if observed.status == .readyToPlay {
                    self.isLoadingTrack = false
                }
            }
        }
    }

    private func fallbackToWebView(for video: YouTubeVideoItem) {
        avPlayer.pause()
        avPlayer.replaceCurrentItem(with: nil)
        activeEngine = .webFallback
        sourceKind = .youtube
        isLoadingTrack = false
        isBuffering = false
        beginTrackTransitionKeepAlive()
        browser.isWebFallbackActive = true
        browser.setCleanPlayerMode(true)
        browser.navigateSmart(video.watchUrl, resetPlaylist: !playlistPlaybackActive)
        showToast("สลับไปโหมดวิดีโอสำรอง (Clean Player + Shield)")
    }

    private func beginTrackTransitionKeepAlive() {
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

        Task { [weak self] in
            guard let self else { return }
            let fetched = await YouTubeNativeService.fetchPlaylistTracks(
                playlistId: playlistId,
                initialVideoId: startVideoId
            )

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
            self.showToast("บันทึก \"\(plName)\" (\(tracks.count) เพลง) เข้า Library แล้ว!")
        }
    }

    func saveActiveYouTubePlaylistToLibrary() {
        guard !activeYouTubePlaylistTracks.isEmpty else { return }
        let name = activeYouTubePlaylistTitle ?? "YouTube Playlist"
        let tracks = activeYouTubePlaylistTracks.map { PlaylistTrack(title: $0.title, url: $0.watchUrl) }
        playlistStore.createPlaylist(name: name, tracks: tracks)
        showToast("บันทึก \"\(name)\" (\(tracks.count) เพลง) เข้า Library แล้ว!")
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

        let lower = trimmed.lowercased()
        let isDirectAudio = lower.hasSuffix(".mp3") || lower.hasSuffix(".m4a") || lower.hasSuffix(".aac") ||
            lower.hasSuffix(".wav") || lower.hasSuffix(".flac") || lower.hasSuffix(".m3u8") ||
            lower.contains("ice1.") || lower.contains("stream.")

        if isDirectAudio, let url = URL(string: trimmed) {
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
        avPlayer.pause()
        avPlayer.replaceCurrentItem(with: nil)
        activeEngine = .webFallback
        sourceKind = .webUrl
        currentVideo = nil
        currentRadioStation = nil
        currentTrackUrl = trimmed
        nowPlayingTitle = title ?? trimmed
        nowPlayingSubtitle = URL(string: trimmed)?.host ?? "Web"
        nowPlayingThumbnailUrl = nil
        browser.isWebFallbackActive = true
        browser.navigateSmart(trimmed, resetPlaylist: !fromPlaylist)
        showFullPlayer = true
    }

    // MARK: - Native Radio & Local Files (via AVPlayer)

    func playRadioStation(_ station: RadioStation, fromPlaylist: Bool = false) {
        guard let url = URL(string: station.streamUrl) else {
            showToast("ลิงก์สตรีมวิทยุไม่ถูกต้อง")
            return
        }
        loadTask?.cancel()
        browser.stopAndIdle()

        if !fromPlaylist {
            playlistPlaybackActive = false
        }
        activeEngine = .nativeAVPlayer
        sourceKind = .radio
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
        isLoadingTrack = true

        let item = AVPlayerItem(url: url)
        observePlayerItemStatus(item, videoForFallback: nil)

        AudioSessionManager.shared.startBackgroundKeepAlive()
        avPlayer.replaceCurrentItem(with: item)
        avPlayer.defaultRate = 1.0
        avPlayer.volume = Float(max(0, min(100, settings.musicVolume))) / 100.0
        avPlayer.isMuted = settings.isMuted
        avPlayer.play()
        publishNowPlaying()
    }

    func importAndPlayLocalFiles(urls: [URL]) {
        let localDir = FileManager.default.temporaryDirectory.appendingPathComponent("kong_local_audio", isDirectory: true)
        try? FileManager.default.createDirectory(at: localDir, withIntermediateDirectories: true)

        let startIdx = localTracks.count
        for url in urls {
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }

            let filename = url.lastPathComponent
            let dest = localDir.appendingPathComponent("\(UUID().uuidString.prefix(6))_\(filename)")
            if (try? FileManager.default.copyItem(at: url, to: dest)) != nil {
                let cleanName = url.deletingPathExtension().lastPathComponent
                localTracks.append(LocalAudioTrack(title: cleanName, fileURL: dest))
            }
        }

        if localTracks.count > startIdx {
            playLocalTrack(at: startIdx)
            showToast("เพิ่มไฟล์เพลงแล้ว \(localTracks.count - startIdx) ไฟล์")
        } else {
            showToast("ไม่สามารถเปิดไฟล์เพลงนี้ได้")
        }
    }

    func playLocalTrack(at index: Int) {
        guard index >= 0, index < localTracks.count else { return }
        let track = localTracks[index]
        loadTask?.cancel()
        browser.stopAndIdle()

        playlistPlaybackActive = false
        userExplicitlyPaused = false
        lastUserPauseAt = .distantPast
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

        let item = AVPlayerItem(url: track.fileURL)
        observePlayerItemStatus(item, videoForFallback: nil)

        AudioSessionManager.shared.startBackgroundKeepAlive()
        avPlayer.replaceCurrentItem(with: item)
        avPlayer.defaultRate = Float(settings.playbackSpeed)
        avPlayer.volume = Float(max(0, min(100, settings.musicVolume))) / 100.0
        avPlayer.isMuted = settings.isMuted
        avPlayer.playImmediately(atRate: Float(settings.playbackSpeed))
        publishNowPlaying()
    }

    // MARK: - Offline Downloaded Media Playback & Download Shortcuts

    func playDownloadedItem(_ item: DownloadedMediaItem) {
        let url = downloadManager.fileURL(for: item)
        guard FileManager.default.fileExists(atPath: url.path) else {
            showToast("ไม่พบไฟล์ในเครื่องแล้ว")
            return
        }
        loadTask?.cancel()
        browser.stopAndIdle()

        playlistPlaybackActive = false
        userExplicitlyPaused = false
        lastUserPauseAt = .distantPast
        currentDownloadedItemId = item.id
        activeEngine = .nativeAVPlayer
        sourceKind = .localFile
        isPlayingOfflineVideo = item.isVideo
        currentVideo = nil
        currentStream = nil
        currentRadioStation = nil
        currentTrackUrl = url.absoluteString
        nowPlayingTitle = item.title
        nowPlayingSubtitle = "ไฟล์ออฟไลน์ (\(item.format) • \(item.formattedSize))"
        nowPlayingThumbnailUrl = item.thumbnailUrl
        currentTime = 0
        duration = 0
        playbackProgress = 0

        let avItem = AVPlayerItem(url: url)
        observePlayerItemStatus(avItem, videoForFallback: nil)

        AudioSessionManager.shared.startBackgroundKeepAlive()
        avPlayer.replaceCurrentItem(with: avItem)
        avPlayer.defaultRate = Float(settings.playbackSpeed)
        avPlayer.volume = Float(max(0, min(100, settings.musicVolume))) / 100.0
        avPlayer.isMuted = settings.isMuted
        avPlayer.preventsDisplaySleepDuringVideoPlayback = item.isVideo
        avPlayer.playImmediately(atRate: Float(settings.playbackSpeed))
        publishNowPlaying()

        if item.isVideo {
            showFullPlayer = true
        }
    }

    func downloadVideoAudio(_ video: YouTubeVideoItem) {
        downloadManager.downloadYouTubeAudio(video: video, otaClients: otaManager.loadConfig()?.innertubeClients)
        showToast("เริ่มดาวน์โหลดเสียง (M4A): \(video.title.prefix(24))")
    }

    func downloadVideoMP4(_ video: YouTubeVideoItem) {
        downloadManager.downloadYouTubeVideo(video: video, otaClients: otaManager.loadConfig()?.innertubeClients)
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

    func play() {
        userExplicitlyPaused = false
        lastUserPauseAt = .distantPast
        AudioSessionManager.shared.startBackgroundKeepAlive()
        if activeEngine == .webFallback {
            browser.sendMediaCommand("play")
            isPlaying = true
        } else {
            let rate: Float = (sourceKind == .radio) ? 1.0 : Float(settings.playbackSpeed)
            avPlayer.playImmediately(atRate: rate)
        }
        publishNowPlaying()
    }

    func pause() {
        userExplicitlyPaused = true
        lastUserPauseAt = Date()
        isPlaying = false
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
        if isPlaying {
            pause()
        } else {
            play()
        }
    }

    func seek(to seconds: Double) {
        guard duration > 0 else { return }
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
        showToast("เพิ่ม \"\(video.title.prefix(26))\" เป็นเพลงถัดไปแล้ว")
    }

    // MARK: - Next / Previous / Auto-Advance (Zero-Spin Preload)

    private func handleTrackEnded() {
        if sleepAtEndOfTrack {
            triggerSleepStop()
            return
        }
        beginTrackTransitionKeepAlive()
        playNext()
    }

    func playNext() {
        beginTrackTransitionKeepAlive()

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
            if let dlId = currentDownloadedItemId, !downloadManager.items.isEmpty {
                if let idx = downloadManager.items.firstIndex(where: { $0.id == dlId }) {
                    let nextIdx = (idx + 1) % downloadManager.items.count
                    playDownloadedItem(downloadManager.items[nextIdx])
                    return
                }
            }
            if !localTracks.isEmpty {
                playLocalTrack(at: (currentLocalIndex + 1) % localTracks.count)
                return
            }
        }

        if playlistPlaybackActive {
            let tracks = playlistStore.activePlaylist.tracks
            guard !tracks.isEmpty else { return }
            let nextIdx: Int
            if settings.shuffleEnabled && tracks.count > 1 {
                var r = Int.random(in: 0..<tracks.count)
                while r == currentTrackIndex { r = Int.random(in: 0..<tracks.count) }
                nextIdx = r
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

        // If Up-Next queue wasn't populated yet for a YouTube video, fetch related now while keeping background alive!
        if sourceKind == .youtube, let cur = currentVideo {
            let hideShorts = settings.hideYouTubeShorts
            let curId = cur.id
            Task { [weak self] in
                let related = await YouTubeNativeService.fetchRelated(videoId: curId, hideShorts: hideShorts)
                await MainActor.run {
                    guard let self else { return }
                    if let first = related.first {
                        self.upNextQueue = Array(related.dropFirst())
                        self.playVideo(first, fromPlaylist: false, keepExistingQueue: false)
                    } else if self.activeEngine == .webFallback {
                        self.browser.sendMediaCommand("next")
                    }
                }
            }
            return
        }

        if activeEngine == .webFallback {
            browser.sendMediaCommand("next")
        }
    }

    func playPrevious() {
        // If >4 seconds into track, restart current track first
        if activeEngine == .nativeAVPlayer && currentTime > 4.0 && sourceKind != .radio {
            seek(to: 0)
            return
        }

        beginTrackTransitionKeepAlive()

        if sourceKind == .radio {
            let list = RadioStation.presets
            if let cur = currentRadioStation, let idx = list.firstIndex(of: cur) {
                playRadioStation(list[(idx - 1 + list.count) % list.count])
            }
            return
        }

        if sourceKind == .localFile {
            if let dlId = currentDownloadedItemId, !downloadManager.items.isEmpty {
                if let idx = downloadManager.items.firstIndex(where: { $0.id == dlId }) {
                    let prevIdx = (idx - 1 + downloadManager.items.count) % downloadManager.items.count
                    playDownloadedItem(downloadManager.items[prevIdx])
                    return
                }
            }
            if !localTracks.isEmpty {
                playLocalTrack(at: (currentLocalIndex - 1 + localTracks.count) % localTracks.count)
                return
            }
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
            playVideo(prevVideo, fromPlaylist: false, recordHistory: false)
            return
        }

        if activeEngine == .webFallback {
            browser.sendMediaCommand("prev")
        }
    }

    private func preloadNextTrackIfNeeded() {
        var nextVideoId: String? = nil

        if playlistPlaybackActive {
            let tracks = playlistStore.activePlaylist.tracks
            if !tracks.isEmpty && !settings.shuffleEnabled {
                let candidate = currentTrackIndex + 1
                let idx = candidate < tracks.count ? candidate : (settings.repeatPlaylist ? 0 : -1)
                if idx >= 0 {
                    nextVideoId = YouTubeNativeService.extractVideoId(from: tracks[idx].url)
                }
            }
        } else if let firstUpNext = upNextQueue.first {
            nextVideoId = firstUpNext.id
        }

        guard let targetId = nextVideoId,
              preloadedStream?.videoId != targetId,
              preloadingVideoId != targetId else { return }

        preloadingVideoId = targetId
        let otaClients = otaManager.loadConfig()?.innertubeClients
        Task { [weak self] in
            let extracted = await YouTubeNativeService.extractStream(videoId: targetId, otaClients: otaClients)
            await MainActor.run {
                guard let self else { return }
                if self.preloadingVideoId == targetId {
                    self.preloadedStream = extracted
                    self.preloadingVideoId = nil
                }
            }
        }
    }

    // MARK: - Playlist Control

    func saveCurrentTrack() {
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
            currentTrackIndex = -1
            playlistPlaybackActive = false
        }
    }

    // MARK: - Audio-Only <-> Video HD, Speed, Volume, Sleep Timer, Cache, OTA

    func toggleAudioOnly() {
        settings.audioOnlyEco.toggle()
        avPlayer.preventsDisplaySleepDuringVideoPlayback = !settings.audioOnlyEco
        browser.pushEcoConfigToPage()

        if sourceKind == .youtube, let video = currentVideo {
            if let stream = currentStream,
               let newUrl = stream.preferredUrl(audioOnly: settings.audioOnlyEco) {
                let resumeSec = currentTime
                startNativeStream(stream: stream, url: newUrl, seekTo: resumeSec)
            } else if settings.audioOnlyEco && activeEngine == .webFallback {
                // Switching back from Web Fallback Video HD to Audio-Only -> try Native AVPlayer M4A!
                playVideo(video, fromPlaylist: playlistPlaybackActive, keepExistingQueue: true, recordHistory: false)
            } else if !settings.audioOnlyEco && activeEngine == .nativeAVPlayer {
                // Current stream has no direct HD video (only M4A) -> use Clean Web Player for HD video!
                fallbackToWebView(for: video)
            }
        }

        showToast(settings.audioOnlyEco ? "โหมด Audio-Only (ประหยัดแบตสูงสุด)" : "โหมดวิดีโอ HD (ไม่มีโฆษณา)")
    }

    func enterFullscreenVideo() {
        if settings.audioOnlyEco {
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
        if settings.audioOnlyEco {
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
    }

    func setVolumeExact(_ percent: Int) {
        let clamped = max(0, min(100, percent))
        settings.musicVolume = clamped
        if clamped > 0 && settings.isMuted {
            settings.isMuted = false
            avPlayer.isMuted = false
        }
        avPlayer.volume = Float(clamped) / 100.0
        AudioSessionManager.shared.setFineSystemVolume(percent: clamped)
        browser.setVolumeExact(clamped)
    }

    func toggleMute() {
        settings.isMuted.toggle()
        avPlayer.isMuted = settings.isMuted
        browser.toggleMute()
    }

    func toggleMixWithGames() {
        settings.mixWithGames.toggle()
        AudioSessionManager.shared.configure(mixWithGames: settings.mixWithGames)
        showToast(settings.mixWithGames ? "GameMix: เล่นเพลงพร้อมเกมไม่ตัด" : "LockCtrl: โชว์ปุ่มคุมเต็มรูปแบบบนหน้าจอล็อก")
    }

    func toggleAdBlock() {
        browser.toggleAdBlock()
    }

    func setSleepTimer(minutes: Int) {
        cancelSleepTimer()
        guard minutes > 0 else { return }
        sleepSelectedMinutes = minutes
        sleepRemainingSeconds = minutes * 60
        sleepAtEndOfTrack = false
        showToast("ปิดเพลงใน \(minutes) นาที")

        sleepTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let rem = self.sleepRemainingSeconds else { return }
                if rem <= 1 {
                    self.triggerSleepStop()
                } else {
                    self.sleepRemainingSeconds = rem - 1
                }
            }
        }
    }

    func setSleepAtEndOfTrack() {
        cancelSleepTimer()
        sleepAtEndOfTrack = true
        showToast("จะหยุดเมื่อจบเพลงนี้")
    }

    func cancelSleepTimer() {
        sleepTimer?.invalidate()
        sleepTimer = nil
        sleepSelectedMinutes = nil
        sleepRemainingSeconds = nil
        sleepAtEndOfTrack = false
    }

    private func triggerSleepStop() {
        cancelSleepTimer()
        playlistPlaybackActive = false
        pause()
        AudioSessionManager.shared.stopBackgroundKeepAlive()
        showToast("หมดเวลา — หยุดเพลงแล้ว")
    }

    func cleanCache() {
        preloadedStream = nil
        preloadingVideoId = nil
        URLCache.shared.removeAllCachedResponses()
        browser.cleanCache()
        showToast("ล้างแคช & คืน RAM แล้ว!")
    }

    func syncOTAAndReload() async {
        await browser.syncOTAAndReload()
        preloadedStream = nil
        showToast(otaManager.statusMessage ?? "อัปเดต OTA สำเร็จ!")
    }

    // MARK: - Lock Screen Artwork & Metadata

    private func publishNowPlaying() {
        AudioSessionManager.shared.updateNowPlaying(
            title: nowPlayingTitle,
            artist: nowPlayingSubtitle,
            isPlaying: isPlaying,
            duration: duration,
            elapsed: currentTime,
            artwork: currentArtworkImage
        )
    }

    private func loadArtworkImage(from urlString: String) {
        artworkTask?.cancel()
        currentArtworkImage = nil
        guard let url = URL(string: urlString) else { return }
        artworkTask = Task { [weak self] in
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let image = UIImage(data: data),
                  !Task.isCancelled else { return }
            await MainActor.run {
                self?.currentArtworkImage = image
                self?.publishNowPlaying()
            }
        }
    }
}

// MARK: - Native AVPlayerViewController Wrapper (Video HD + Native PiP + Native Fullscreen)

struct NativeVideoPlayerView: UIViewControllerRepresentable {
    let player: AVPlayer

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let vc = AVPlayerViewController()
        vc.player = player
        vc.allowsPictureInPicturePlayback = true
        vc.canStartPictureInPictureAutomaticallyFromInline = true
        vc.updatesNowPlayingInfoCenter = false // Managed centrally by AudioSessionManager
        vc.showsPlaybackControls = true
        vc.videoGravity = .resizeAspect
        return vc
    }

    func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {
        if uiViewController.player !== player {
            uiViewController.player = player
        }
    }
}
