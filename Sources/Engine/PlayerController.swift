import Foundation
import SwiftUI
import UIKit

@MainActor
final class PlayerController: ObservableObject {
    let settings: AppSettings
    let library: LibraryStore
    let engine: YouTubeWebEngine

    @Published var currentTrack: VideoTrack? = nil
    @Published var upNextQueue: [VideoTrack] = []
    @Published var playHistory: [VideoTrack] = []

    @Published var isPlaying: Bool = false
    @Published var isLoading: Bool = false
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var progress: Double = 0
    @Published var currentArtwork: UIImage? = nil
    @Published var showPlayerSheet: Bool = false
    @Published var showBlackoutOverlay: Bool = false

    // SponsorBlock
    @Published var sponsorSegments: [YouTubeSearchService.SponsorSegment] = []
    @Published var lastSkippedSegment: YouTubeSearchService.SponsorSegment? = nil

    // Sleep Timer
    @Published var sleepRemainingSeconds: Int? = nil
    @Published var sleepSelectedMinutes: Int? = nil
    @Published var sleepAtEndOfTrack: Bool = false

    // Toast
    @Published var toastMessage: String? = nil

    // Internal playback state
    private var userExplicitlyPaused: Bool = false
    private var isInTrackTransition: Bool = false
    private var isAppInBackground: Bool = false
    private var handledEndForVideoId: String = ""
    private var skippedSponsorIds: Set<String> = []
    private var lastNowPlayingPushAt: Date = .distantPast
    private var lastNowPlayingTrackId: String = ""
    private var lastNowPlayingState: Bool = false
    private var lastNowPlayingDuration: Double = 0
    private var endWatchdogVideoId: String = ""
    private var endWatchdogTargetFireDate: Date? = nil

    private var artworkTask: Task<Void, Never>?
    private var relatedTask: Task<Void, Never>?
    private var nextFetchTask: Task<Void, Never>?
    private var sponsorTask: Task<Void, Never>?
    private var sponsorUndoHideTask: Task<Void, Never>?
    private var endWatchdogTask: Task<Void, Never>?
    private var bgResumeTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var sleepTimer: Timer?
    private var sleepEndDate: Date?
    private var lifecycleObservers: [NSObjectProtocol] = []

    var sleepBadge: String? {
        if sleepAtEndOfTrack { return "จบเพลงนี้" }
        guard let sec = sleepRemainingSeconds, sec > 0 else { return nil }
        return String(format: "%d:%02d", sec / 60, sec % 60)
    }

    init(settings: AppSettings, library: LibraryStore) {
        self.settings = settings
        self.library = library
        self.engine = YouTubeWebEngine()

        setupEngineCallbacks()
        setupAudioSessionCallbacks()
        setupLifecycleObservers()
    }

    // MARK: - Wiring

    private func setupEngineCallbacks() {
        engine.onStateUpdate = { [weak self] playing, cur, dur, vid, webTitle in
            guard let self else { return }
            guard let active = self.currentTrack else { return }
            // Ignore stale telemetry from previous video during transition
            if !vid.isEmpty && vid != active.id {
                return
            }

            let safeDur = (dur.isFinite && dur > 0) ? dur : 0
            let safeCur = (cur.isFinite && cur >= 0) ? cur : 0

            let prevPlaying = self.isPlaying
            self.isPlaying = playing
            self.currentTime = safeCur
            if safeDur > 0 {
                self.duration = safeDur
            }
            let effectiveDur = self.duration
            self.progress = effectiveDur > 0 ? max(0, min(1, safeCur / effectiveDur)) : 0

            if playing {
                let justStarted = self.isLoading || self.isInTrackTransition
                self.isLoading = false
                self.isInTrackTransition = false
                if justStarted {
                    self.engine.updateMediaMetadata(
                        title: active.title,
                        artist: active.channel.isEmpty ? "YouTube" : active.channel,
                        artworkUrl: active.thumbnailUrl
                    )
                }
                // Always stop silent keep-alive as soon as WKWebView audio is actively playing
                // so main-process AVAudioPlayer NEVER fights WebContent's audio session!
                AudioSessionManager.shared.stopKeepAlive()
                if !self.isAppInBackground {
                    AudioSessionManager.shared.endTransitionBackgroundTask()
                }
                self.checkSponsorBlock(at: safeCur)

                // Always keep native Swift end-of-track watchdog armed for the full remaining duration
                // (not just <= 5s!) so auto-next still fires even if iOS throttles JS timers while locked/CarPlay!
                if effectiveDur > 5 && !active.isLive && !self.userExplicitlyPaused {
                    let rem = max(0, effectiveDur - safeCur)
                    self.scheduleEndWatchdog(remainingTrackSeconds: rem, videoId: active.id)
                }
            }

            // Fill in real title if track was launched via raw URL
            if !webTitle.isEmpty && active.title == "YouTube Video" {
                self.currentTrack = VideoTrack(
                    id: active.id,
                    title: webTitle,
                    channel: active.channel,
                    durationText: active.durationText,
                    isLive: active.isLive,
                    thumbnailUrl: active.thumbnailUrl
                )
            }

            let stateFlipped = (prevPlaying != playing)
            let durChanged = abs(effectiveDur - self.lastNowPlayingDuration) > 1.5
            let trackChanged = (active.id != self.lastNowPlayingTrackId)
            let driftDue = Date().timeIntervalSince(self.lastNowPlayingPushAt) >= 12.0
            if stateFlipped || durChanged || trackChanged || driftDue {
                self.publishNowPlaying()
            }
        }

        engine.onTrackEnded = { [weak self] videoId in
            self?.handleTrackEnded(videoId: videoId)
        }

        engine.onRemoteCommand = { [weak self] cmd in
            guard let self else { return }
            switch cmd {
            case "play": self.play()
            case "pause": self.pause()
            case "playing_sync":
                self.userExplicitlyPaused = false
                self.isPlaying = true
                AudioSessionManager.shared.configureCategoryIfNeeded()
                self.rescheduleEndWatchdogIfNeeded(force: true)
                self.publishNowPlaying()
            case "paused_sync":
                self.userExplicitlyPaused = true
                self.isPlaying = false
                self.cancelEndWatchdog()
                self.bgResumeTask?.cancel()
                AudioSessionManager.shared.stopKeepAlive()
                self.publishNowPlaying()
            case "next": self.playNext()
            case "prev": self.playPrevious()
            default: break
            }
        }

        engine.onLoadError = { [weak self] err in
            self?.isLoading = false
            self?.showToast("โหลดเพลงไม่สำเร็จ: \(err)")
        }
    }

    private func setupAudioSessionCallbacks() {
        let audio = AudioSessionManager.shared
        audio.onPlay = { [weak self] in self?.play() }
        audio.onPause = { [weak self] in self?.pause() }
        audio.onTogglePlayPause = { [weak self] in self?.togglePlayPause() }
        audio.onNext = { [weak self] in self?.playNext() }
        audio.onPrevious = { [weak self] in self?.playPrevious() }
        audio.onSeek = { [weak self] sec in self?.seek(to: sec) }
        audio.onRouteDisconnected = { [weak self] in
            if self?.isPlaying == true {
                self?.pause()
            }
        }
        audio.onAudioRouteRestored = { [weak self] isCarPlay in
            guard let self, self.currentTrack != nil, !self.userExplicitlyPaused else { return }
            self.engine.notifyAudioRouteChanged(isCarPlay: isCarPlay)
            self.rescheduleEndWatchdogIfNeeded(force: true)
        }
        audio.onInterruptionEnded = { [weak self] shouldResume in
            guard let self, shouldResume, self.currentTrack != nil, !self.userExplicitlyPaused else { return }
            self.engine.notifyAudioRouteChanged(isCarPlay: AudioSessionManager.shared.isCarPlayConnected)
            self.rescheduleEndWatchdogIfNeeded(force: true)
        }
    }

    private func setupLifecycleObservers() {
        let nc = NotificationCenter.default
        lifecycleObservers.append(
            nc.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.currentTrack != nil, !self.userExplicitlyPaused else { return }
                    AudioSessionManager.shared.configureCategoryIfNeeded()
                }
            }
        )
        lifecycleObservers.append(
            nc.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.handleEnterBackground()
                }
            }
        )
        lifecycleObservers.append(
            nc.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.handleEnterForeground()
                }
            }
        )
    }

    private func handleEnterBackground() {
        isAppInBackground = true
        guard currentTrack != nil && !userExplicitlyPaused else { return }
        AudioSessionManager.shared.configureCategoryIfNeeded()
        engine.notifyAppBackground(true)
        rescheduleEndWatchdogIfNeeded(force: true)

        // Safeguard resume kicks if iOS WebKit synthetically paused video on screen lock
        bgResumeTask?.cancel()
        bgResumeTask = Task { @MainActor [weak self] in
            for delayNs in [UInt64(150_000_000), UInt64(450_000_000), UInt64(1_000_000_000)] {
                try? await Task.sleep(nanoseconds: delayNs)
                guard let self, !Task.isCancelled, self.isAppInBackground, !self.userExplicitlyPaused else { return }
                self.engine.play()
            }
        }
    }

    private func handleEnterForeground() {
        isAppInBackground = false
        bgResumeTask?.cancel()
        engine.notifyAppBackground(false)
        if !isPlaying && userExplicitlyPaused {
            AudioSessionManager.shared.stopKeepAlive()
        } else if currentTrack != nil && !userExplicitlyPaused {
            rescheduleEndWatchdogIfNeeded(force: false)
        }
    }

    // MARK: - Playback API

    func playTrack(
        _ track: VideoTrack,
        keepQueue: Bool = false,
        pushToHistory: Bool = true,
        openSheet: Bool = false
    ) {
        if let pid = track.playlistId, !pid.isEmpty {
            playYouTubePlaylist(playlistId: pid, title: track.title, openSheet: openSheet)
            return
        }

        cancelEndWatchdog()
        relatedTask?.cancel()
        nextFetchTask?.cancel()
        sponsorTask?.cancel()
        sponsorUndoHideTask?.cancel()

        if pushToHistory, let prev = currentTrack, prev.id != track.id {
            playHistory.append(prev)
            if playHistory.count > 40 { playHistory.removeFirst() }
        }

        currentTrack = track
        userExplicitlyPaused = false
        isInTrackTransition = true
        handledEndForVideoId = ""
        isLoading = true
        currentTime = 0
        duration = 0
        progress = 0
        sponsorSegments = []
        skippedSponsorIds = []
        lastSkippedSegment = nil

        if openSheet {
            showPlayerSheet = true
        }

        library.recordHistory(track)
        let shouldUseKeepAlive = isAppInBackground && !AudioSessionManager.shared.isCarPlayConnected
        AudioSessionManager.shared.beginTransitionBackgroundTask(useSilentKeepAlive: shouldUseKeepAlive)
        loadArtwork(from: track.thumbnailUrl)
        publishNowPlaying()

        // Load in persistent WebView (SPA in-place when already on YouTube!)
        engine.loadVideo(videoId: track.id, speed: settings.playbackSpeed)
        engine.updateMediaMetadata(
            title: track.title,
            artist: track.channel.isEmpty ? "YouTube" : track.channel,
            artworkUrl: track.thumbnailUrl
        )

        // Fetch SponsorBlock segments in background
        if settings.sponsorBlockEnabled {
            let vid = track.id
            sponsorTask = Task { [weak self] in
                let segs = await YouTubeSearchService.fetchSponsorSegments(videoId: vid)
                await MainActor.run {
                    guard let self, !Task.isCancelled, self.currentTrack?.id == vid else { return }
                    self.sponsorSegments = segs
                }
            }
        }

        // Auto-populate Up Next queue from YouTube Related songs if starting a standalone track
        if !keepQueue {
            let vid = track.id
            relatedTask = Task { [weak self] in
                let related = await YouTubeSearchService.fetchRelated(videoId: vid)
                await MainActor.run {
                    guard let self, !Task.isCancelled, self.currentTrack?.id == vid else { return }
                    if !related.isEmpty {
                        self.upNextQueue = related
                    }
                }
            }
        }
    }

    func playPlaylist(_ playlist: UserPlaylist, startingAt index: Int = 0) {
        guard !playlist.tracks.isEmpty else {
            showToast("เพลย์ลิสต์นี้ยังไม่มีเพลง")
            return
        }
        let safeIdx = max(0, min(playlist.tracks.count - 1, index))
        let first = playlist.tracks[safeIdx]
        var remaining = Array(playlist.tracks[(safeIdx + 1)...])
        if settings.repeatMode == .all && safeIdx > 0 {
            remaining.append(contentsOf: playlist.tracks[..<safeIdx])
        }
        upNextQueue = remaining
        playTrack(first, keepQueue: true, openSheet: false)
    }

    func playYouTubePlaylist(playlistId: String, title: String? = nil, startVideoId: String? = nil, openSheet: Bool = true) {
        isLoading = true
        showToast("กำลังโหลดเพลย์ลิสต์ YouTube...")
        Task { [weak self] in
            let fetched = await YouTubeSearchService.fetchPlaylistTracks(playlistId: playlistId, initialVideoId: startVideoId)
            await MainActor.run {
                guard let self else { return }
                guard !fetched.tracks.isEmpty else {
                    self.isLoading = false
                    self.showToast("ไม่พบเพลงในเพลย์ลิสต์นี้")
                    return
                }
                var ordered = fetched.tracks
                if let startId = startVideoId, let idx = ordered.firstIndex(where: { $0.id == startId }), idx > 0 {
                    ordered = Array(ordered[idx...]) + Array(ordered[..<idx])
                }
                let first = ordered.removeFirst()
                self.upNextQueue = ordered
                self.showToast("โหลดสำเร็จ: \(title ?? fetched.title) (\(fetched.tracks.count) เพลง)")
                self.playTrack(first, keepQueue: true, openSheet: openSheet)
            }
        }
    }

    func playFromQueue(_ track: VideoTrack) {
        if let idx = upNextQueue.firstIndex(where: { $0.id == track.id }) {
            upNextQueue.remove(at: idx)
        }
        playTrack(track, keepQueue: true)
    }

    func enqueueNext(_ track: VideoTrack) {
        guard !track.isPlaylist else { return }
        upNextQueue.removeAll { $0.id == track.id }
        upNextQueue.insert(track, at: 0)
        showToast("เพิ่ม \"\(track.title.prefix(24))\" เป็นเพลงถัดไปแล้ว")
    }

    func play() {
        guard currentTrack != nil else {
            if let recent = library.recentTracks.first {
                playTrack(recent)
            } else if !library.activePlaylist.tracks.isEmpty {
                playPlaylist(library.activePlaylist, startingAt: 0)
            }
            return
        }
        userExplicitlyPaused = false
        AudioSessionManager.shared.stopKeepAlive()
        if isAppInBackground {
            AudioSessionManager.shared.beginTransitionBackgroundTask(useSilentKeepAlive: false)
        } else {
            AudioSessionManager.shared.configureCategoryIfNeeded()
        }
        engine.play()
        isPlaying = true
        rescheduleEndWatchdogIfNeeded(force: true)
        publishNowPlaying()
    }

    func pause() {
        userExplicitlyPaused = true
        isPlaying = false
        cancelEndWatchdog()
        bgResumeTask?.cancel()
        engine.pause()
        AudioSessionManager.shared.stopKeepAlive()
        AudioSessionManager.shared.endTransitionBackgroundTask()
        publishNowPlaying()
    }

    func togglePlayPause() {
        if isPlaying { pause() } else { play() }
    }

    func seek(to seconds: Double) {
        guard duration > 0, seconds.isFinite else { return }
        let clamped = max(0, min(duration, seconds))
        currentTime = clamped
        progress = clamped / duration
        if clamped < duration - 2.0 {
            handledEndForVideoId = ""
        }
        engine.seek(to: clamped)
        rescheduleEndWatchdogIfNeeded(force: true)
        publishNowPlaying()
    }

    func setSpeed(_ speed: Double) {
        settings.playbackSpeed = speed
        engine.setPlaybackSpeed(speed)
        rescheduleEndWatchdogIfNeeded(force: true)
        publishNowPlaying()
    }

    func cycleRepeatMode() {
        settings.repeatMode = settings.repeatMode.next
        showToast(settings.repeatMode.thaiLabel)
    }

    // MARK: - Next / Previous / Verified Native End-of-Track Watchdog

    private func cancelEndWatchdog() {
        endWatchdogTask?.cancel()
        endWatchdogTask = nil
        endWatchdogTargetFireDate = nil
        endWatchdogVideoId = ""
    }

    private func rescheduleEndWatchdogIfNeeded(force: Bool) {
        guard let active = currentTrack,
              !active.isLive,
              !userExplicitlyPaused,
              duration > 5 else { return }
        let rem = max(0, duration - currentTime)
        scheduleEndWatchdog(remainingTrackSeconds: rem, videoId: active.id, force: force)
    }

    private func scheduleEndWatchdog(remainingTrackSeconds: Double, videoId: String, force: Bool = false) {
        let speed = max(0.5, settings.playbackSpeed)
        let realWait = max(1.0, (remainingTrackSeconds / speed) + 1.5)
        let newFireDate = Date().addingTimeInterval(realWait)

        if !force,
           endWatchdogVideoId == videoId,
           let existing = endWatchdogTargetFireDate,
           abs(existing.timeIntervalSince(newFireDate)) < 2.0 {
            return
        }

        endWatchdogTask?.cancel()
        endWatchdogVideoId = videoId
        endWatchdogTargetFireDate = newFireDate

        endWatchdogTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(realWait * 1_000_000_000))
            guard let self, !Task.isCancelled,
                  self.currentTrack?.id == videoId,
                  !self.userExplicitlyPaused,
                  self.handledEndForVideoId != videoId else { return }

            // Verify actual playback state before advancing (prevents premature skip if track buffered)
            if let snap = await self.engine.queryPlaybackSnapshot(),
               (snap.videoId.isEmpty || snap.videoId == videoId) {
                let actuallyEnded = snap.ended
                    || snap.playerState == 0
                    || (snap.duration > 5 && snap.currentTime >= snap.duration - 1.8)
                if !actuallyEnded && snap.playing && snap.duration > 5 {
                    let actualRem = max(0.5, snap.duration - snap.currentTime)
                    self.scheduleEndWatchdog(remainingTrackSeconds: actualRem, videoId: videoId, force: true)
                    return
                }
            }
            self.handleTrackEnded(videoId: videoId)
        }
    }

    private func handleTrackEnded(videoId: String) {
        cancelEndWatchdog()
        guard let active = currentTrack, active.id == videoId || videoId.isEmpty else { return }
        guard handledEndForVideoId != active.id else { return }
        handledEndForVideoId = active.id

        if sleepAtEndOfTrack {
            cancelSleepTimer()
            pause()
            showToast("จบเพลงแล้ว — หยุดเล่นตามที่ตั้งไว้")
            return
        }

        if settings.repeatMode == .one {
            handledEndForVideoId = ""
            engine.resetEndedState()
            seek(to: 0)
            engine.play()
            return
        }

        let shouldUseKeepAlive = isAppInBackground && !AudioSessionManager.shared.isCarPlayConnected
        AudioSessionManager.shared.beginTransitionBackgroundTask(useSilentKeepAlive: shouldUseKeepAlive)
        playNext()
    }

    func playNext() {
        guard let cur = currentTrack else { return }
        let shouldUseKeepAlive = isAppInBackground && !AudioSessionManager.shared.isCarPlayConnected
        AudioSessionManager.shared.beginTransitionBackgroundTask(useSilentKeepAlive: shouldUseKeepAlive)

        if !upNextQueue.isEmpty {
            let nextTrack: VideoTrack
            if settings.shuffleEnabled && upNextQueue.count > 1 {
                let idx = Int.random(in: 0..<upNextQueue.count)
                nextTrack = upNextQueue.remove(at: idx)
            } else {
                nextTrack = upNextQueue.removeFirst()
            }
            if settings.repeatMode == .all {
                upNextQueue.append(cur)
            }
            playTrack(nextTrack, keepQueue: true)

            // Keep queue topped up automatically when running low
            if upNextQueue.count < 3 {
                let targetId = nextTrack.id
                Task { [weak self] in
                    let more = await YouTubeSearchService.fetchRelated(videoId: targetId)
                    await MainActor.run {
                        guard let self else { return }
                        let existing = Set(self.upNextQueue.map(\.id) + [targetId])
                        let fresh = more.filter { !existing.contains($0.id) }
                        self.upNextQueue.append(contentsOf: fresh)
                    }
                }
            }
            return
        }

        // Queue empty: fetch related tracks on the fly while keeping background audio alive!
        let curId = cur.id
        isLoading = true
        nextFetchTask?.cancel()
        nextFetchTask = Task { [weak self] in
            let related = await YouTubeSearchService.fetchRelated(videoId: curId)
            await MainActor.run {
                guard let self, !Task.isCancelled, self.currentTrack?.id == curId else { return }
                if let first = related.first {
                    self.upNextQueue = Array(related.dropFirst())
                    self.playTrack(first, keepQueue: true)
                    return
                }
                // Fallback if related API returned empty: loop active playlist / recent history / current track
                if self.settings.repeatMode == .all {
                    let pool = (self.library.activePlaylist.tracks + self.library.recentTracks)
                        .filter { !$0.isPlaylist && $0.id != curId }
                    if let fallback = pool.first {
                        self.upNextQueue = Array(pool.dropFirst().prefix(15))
                        self.playTrack(fallback, keepQueue: true)
                        return
                    }
                    // Single-track playlist with repeat all -> replay cleanly
                    self.handledEndForVideoId = ""
                    self.engine.resetEndedState()
                    self.seek(to: 0)
                    self.engine.play()
                    self.isLoading = false
                    return
                }
                self.isLoading = false
                self.pause()
            }
        }
    }

    func playPrevious() {
        guard currentTrack != nil else { return }
        if duration > 0 && currentTime > 4.0 {
            seek(to: 0)
            return
        }
        if let prev = playHistory.popLast() {
            if let cur = currentTrack, cur.id != prev.id {
                upNextQueue.removeAll { $0.id == cur.id }
                upNextQueue.insert(cur, at: 0)
            }
            playTrack(prev, keepQueue: true, pushToHistory: false)
        } else {
            seek(to: 0)
        }
    }

    // MARK: - SponsorBlock

    private func checkSponsorBlock(at sec: Double) {
        guard settings.sponsorBlockEnabled, !sponsorSegments.isEmpty else { return }
        guard let seg = sponsorSegments.first(where: {
            !skippedSponsorIds.contains($0.id) && sec >= $0.startTime && sec < ($0.endTime - 0.5)
        }) else { return }

        skippedSponsorIds.insert(seg.id)
        lastSkippedSegment = seg
        let target = duration > 0 ? min(duration - 0.5, seg.endTime) : seg.endTime
        seek(to: max(0, target))
        showToast("ข้าม\(seg.thaiLabel)แล้ว")

        sponsorUndoHideTask?.cancel()
        sponsorUndoHideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            guard let self, !Task.isCancelled else { return }
            if self.lastSkippedSegment?.id == seg.id {
                self.lastSkippedSegment = nil
            }
        }
    }

    func undoLastSponsorSkip() {
        guard let seg = lastSkippedSegment else { return }
        sponsorUndoHideTask?.cancel()
        skippedSponsorIds.insert(seg.id)
        lastSkippedSegment = nil
        seek(to: seg.startTime)
        showToast("ย้อนกลับไปดู\(seg.thaiLabel)")
    }

    // MARK: - Sleep Timer

    func setSleepTimer(minutes: Int) {
        cancelSleepTimer()
        guard minutes > 0 else { return }
        sleepSelectedMinutes = minutes
        sleepEndDate = Date().addingTimeInterval(TimeInterval(minutes * 60))
        sleepRemainingSeconds = minutes * 60
        showToast("ปิดเพลงอัตโนมัติใน \(minutes) นาที")

        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let end = self.sleepEndDate else { return }
                let rem = Int(ceil(end.timeIntervalSinceNow))
                if rem <= 0 {
                    self.cancelSleepTimer()
                    self.pause()
                    self.showToast("หมดเวลา — หยุดเพลงแล้ว")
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

    // MARK: - Helpers

    func toggleSaveCurrentTrack() {
        guard let cur = currentTrack else { return }
        let saved = library.toggleSaveTrack(cur)
        showToast(saved ? "บันทึกเข้า \"\(library.activePlaylist.name)\" แล้ว" : "นำออกจากเพลย์ลิสต์แล้ว")
    }

    func showToast(_ message: String) {
        toastMessage = message
        toastTask?.cancel()
        toastTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            guard let self, !Task.isCancelled else { return }
            if self.toastMessage == message { self.toastMessage = nil }
        }
    }

    private func loadArtwork(from urlStr: String) {
        artworkTask?.cancel()
        currentArtwork = nil
        guard let url = URL(string: urlStr) else { return }
        artworkTask = Task { [weak self] in
            let img: UIImage? = await Task.detached(priority: .utility) {
                guard let (data, resp) = try? await URLSession.shared.data(from: url),
                      let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return nil }
                return UIImage(data: data)
            }.value
            await MainActor.run {
                guard let self, !Task.isCancelled, let img else { return }
                self.currentArtwork = img
                self.publishNowPlaying()
            }
        }
    }

    private func publishNowPlaying() {
        guard let track = currentTrack else { return }
        let effectivePlaying = isPlaying || (isInTrackTransition && !userExplicitlyPaused)
        lastNowPlayingPushAt = Date()
        lastNowPlayingTrackId = track.id
        lastNowPlayingState = effectivePlaying
        lastNowPlayingDuration = duration
        AudioSessionManager.shared.updateNowPlaying(
            title: track.title,
            artist: track.channel.isEmpty ? "YouTube" : track.channel,
            isPlaying: effectivePlaying,
            duration: duration,
            elapsed: currentTime,
            rate: settings.playbackSpeed,
            isLive: track.isLive,
            artwork: currentArtwork
        )
    }
}
