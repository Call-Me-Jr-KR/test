package com.kongtube.car.engine

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import com.kongtube.car.core.AppSettings
import com.kongtube.car.core.LibraryStore
import com.kongtube.car.core.RepeatMode
import com.kongtube.car.core.UserPlaylist
import com.kongtube.car.core.VideoTrack
import com.kongtube.car.core.YouTubeSearchService
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.net.URL
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

class PlayerController(
    private val appContext: Context,
    val settings: AppSettings,
    val library: LibraryStore
) {
    val engine = YouTubeWebEngine(appContext)
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    var currentTrack: VideoTrack? = null
        private set
    val upNextQueue: MutableList<VideoTrack> = mutableListOf()
    val playHistory: MutableList<VideoTrack> = mutableListOf()

    var isPlaying: Boolean = false
        private set
    var isLoading: Boolean = false
        private set
    var currentTime: Double = 0.0
        private set
    var duration: Double = 0.0
        private set
    var currentArtwork: Bitmap? = null
        private set
    var userExplicitlyPaused: Boolean = false
        private set

    var sponsorSegments: List<YouTubeSearchService.SponsorSegment> = emptyList()
        private set
    var lastSkippedSegment: YouTubeSearchService.SponsorSegment? = null
        private set

    private var handledEndForVideoId: String = ""
    private val skippedSponsorIds = HashSet<String>()
    private var endWatchdogVideoId: String = ""
    private var endWatchdogFireAtMs: Long = 0L
    private var lastServiceSyncAtMs: Long = 0L

    private var endWatchdogJob: Job? = null
    private var relatedJob: Job? = null
    private var nextFetchJob: Job? = null
    private var sponsorJob: Job? = null
    private var sponsorHideJob: Job? = null
    private var artworkJob: Job? = null

    var onStateChanged: (() -> Unit)? = null
    var onToast: ((String) -> Unit)? = null

    init {
        wireEngine()
    }

    private fun wireEngine() {
        engine.onStateUpdate = { playing, cur, dur, vid, webTitle ->
            val active = currentTrack
            if (active != null && (vid.isEmpty() || vid == active.id)) {
                val safeDur = if (dur.isFinite() && dur > 0) dur else 0.0
                val safeCur = if (cur.isFinite() && cur >= 0) cur else 0.0
                val prevPlaying = isPlaying

                isPlaying = playing
                currentTime = safeCur
                if (safeDur > 0) duration = safeDur
                val effectiveDur = duration

                if (playing) {
                    isLoading = false
                    checkSponsorBlock(safeCur)
                    if (effectiveDur > 5 && !active.isLive && !userExplicitlyPaused) {
                        scheduleEndWatchdog(max(0.0, effectiveDur - safeCur), active.id)
                    }
                }

                if (webTitle.isNotEmpty() && active.title == "YouTube Video") {
                    currentTrack = active.copy(title = webTitle)
                }

                onStateChanged?.invoke()

                val now = System.currentTimeMillis()
                if (prevPlaying != playing || now - lastServiceSyncAtMs > 5000L) {
                    lastServiceSyncAtMs = now
                    MediaPlaybackService.sync(appContext)
                }
            }
        }

        engine.onTrackEnded = { videoId ->
            handleTrackEnded(videoId)
        }

        engine.onLoadError = { err ->
            isLoading = false
            onToast?.invoke("โหลดเพลงไม่สำเร็จ: $err")
            onStateChanged?.invoke()
        }
    }

    fun playTrack(track: VideoTrack, keepQueue: Boolean = false, pushToHistory: Boolean = true) {
        if (!track.playlistId.isNullOrEmpty()) {
            playYouTubePlaylist(track.playlistId, track.title)
            return
        }

        cancelEndWatchdog()
        relatedJob?.cancel()
        nextFetchJob?.cancel()
        sponsorJob?.cancel()
        sponsorHideJob?.cancel()

        if (pushToHistory) {
            currentTrack?.takeIf { it.id != track.id }?.let { prev ->
                playHistory.add(prev)
                if (playHistory.size > 40) playHistory.removeAt(0)
            }
        }

        currentTrack = track
        userExplicitlyPaused = false
        handledEndForVideoId = ""
        isLoading = true
        currentTime = 0.0
        duration = 0.0
        sponsorSegments = emptyList()
        skippedSponsorIds.clear()
        lastSkippedSegment = null

        library.recordHistory(track)
        loadArtwork(track.thumbnailUrl)
        engine.loadVideo(track.id, settings.playbackSpeed)
        MediaPlaybackService.sync(appContext)
        onStateChanged?.invoke()

        if (settings.sponsorBlockEnabled) {
            val vid = track.id
            sponsorJob = scope.launch {
                val segs = YouTubeSearchService.fetchSponsorSegments(vid)
                if (currentTrack?.id == vid) {
                    sponsorSegments = segs
                }
            }
        }

        if (!keepQueue) {
            val vid = track.id
            relatedJob = scope.launch {
                val related = YouTubeSearchService.fetchRelated(vid)
                if (currentTrack?.id == vid && related.isNotEmpty()) {
                    upNextQueue.clear()
                    upNextQueue.addAll(related)
                    onStateChanged?.invoke()
                }
            }
        }
    }

    fun playPlaylist(playlist: UserPlaylist, startingAt: Int = 0) {
        if (playlist.tracks.isEmpty()) {
            onToast?.invoke("เพลย์ลิสต์นี้ยังไม่มีเพลง")
            return
        }
        val safeIdx = startingAt.coerceIn(0, playlist.tracks.lastIndex)
        val first = playlist.tracks[safeIdx]
        val remaining = mutableListOf<VideoTrack>()
        if (safeIdx + 1 < playlist.tracks.size) {
            remaining.addAll(playlist.tracks.subList(safeIdx + 1, playlist.tracks.size))
        }
        if (settings.repeatMode == RepeatMode.ALL && safeIdx > 0) {
            remaining.addAll(playlist.tracks.subList(0, safeIdx))
        }
        upNextQueue.clear()
        upNextQueue.addAll(remaining)
        playTrack(first, keepQueue = true)
    }

    fun playYouTubePlaylist(playlistId: String, title: String? = null, startVideoId: String? = null) {
        isLoading = true
        onToast?.invoke("กำลังโหลดเพลย์ลิสต์ YouTube...")
        onStateChanged?.invoke()
        scope.launch {
            val (fetchedTitle, list) = YouTubeSearchService.fetchPlaylistTracks(playlistId, startVideoId)
            if (list.isEmpty()) {
                isLoading = false
                onToast?.invoke("ไม่พบเพลงในเพลย์ลิสต์นี้")
                onStateChanged?.invoke()
                return@launch
            }
            val ordered = list.toMutableList()
            if (startVideoId != null) {
                val idx = ordered.indexOfFirst { it.id == startVideoId }
                if (idx > 0) {
                    val rotated = ordered.subList(idx, ordered.size) + ordered.subList(0, idx)
                    ordered.clear()
                    ordered.addAll(rotated)
                }
            }
            val first = ordered.removeAt(0)
            upNextQueue.clear()
            upNextQueue.addAll(ordered)
            onToast?.invoke("โหลดสำเร็จ: ${title ?: fetchedTitle} (${list.size} เพลง)")
            playTrack(first, keepQueue = true)
        }
    }

    fun playFromQueue(track: VideoTrack) {
        upNextQueue.removeAll { it.id == track.id }
        playTrack(track, keepQueue = true)
    }

    fun enqueueNext(track: VideoTrack) {
        if (track.isPlaylist) return
        upNextQueue.removeAll { it.id == track.id }
        upNextQueue.add(0, track)
        onToast?.invoke("เพิ่ม \"${track.title.take(24)}\" เป็นเพลงถัดไปแล้ว")
        onStateChanged?.invoke()
    }

    fun play() {
        val active = currentTrack
        if (active == null) {
            val recent = library.recentTracks.firstOrNull()
            if (recent != null) playTrack(recent)
            else if (library.activePlaylist.tracks.isNotEmpty()) playPlaylist(library.activePlaylist, 0)
            return
        }
        userExplicitlyPaused = false
        engine.play()
        isPlaying = true
        rescheduleEndWatchdog(force = true)
        MediaPlaybackService.sync(appContext)
        onStateChanged?.invoke()
    }

    fun pause(fromUser: Boolean = true) {
        if (fromUser) userExplicitlyPaused = true
        isPlaying = false
        cancelEndWatchdog()
        engine.pause()
        MediaPlaybackService.sync(appContext)
        onStateChanged?.invoke()
    }

    fun togglePlayPause() {
        if (isPlaying) pause(fromUser = true) else play()
    }

    fun seek(seconds: Double) {
        if (duration <= 0 || !seconds.isFinite()) return
        val clamped = seconds.coerceIn(0.0, duration)
        currentTime = clamped
        if (clamped < duration - 2.0) handledEndForVideoId = ""
        engine.seek(clamped)
        rescheduleEndWatchdog(force = true)
        MediaPlaybackService.sync(appContext)
        onStateChanged?.invoke()
    }

    fun setSpeed(speed: Double) {
        settings.playbackSpeed = speed
        engine.setPlaybackSpeed(speed)
        rescheduleEndWatchdog(force = true)
        onStateChanged?.invoke()
    }

    fun cycleRepeatMode() {
        settings.repeatMode = settings.repeatMode.next()
        onToast?.invoke(settings.repeatMode.thaiLabel)
        onStateChanged?.invoke()
    }

    fun toggleShuffle() {
        settings.shuffleEnabled = !settings.shuffleEnabled
        onToast?.invoke(if (settings.shuffleEnabled) "เปิดสุ่มเพลง" else "ปิดสุ่มเพลง")
        onStateChanged?.invoke()
    }

    fun toggleSaveCurrentTrack() {
        val cur = currentTrack ?: return
        val saved = library.toggleSaveTrack(cur)
        onToast?.invoke(if (saved) "บันทึกเข้า \"${library.activePlaylist.name}\" แล้ว" else "นำออกจากเพลย์ลิสต์แล้ว")
        onStateChanged?.invoke()
    }

    private fun cancelEndWatchdog() {
        endWatchdogJob?.cancel()
        endWatchdogJob = null
        endWatchdogVideoId = ""
        endWatchdogFireAtMs = 0L
    }

    private fun rescheduleEndWatchdog(force: Boolean) {
        val active = currentTrack ?: return
        if (active.isLive || userExplicitlyPaused || duration <= 5.0) return
        scheduleEndWatchdog(max(0.0, duration - currentTime), active.id, force)
    }

    private fun scheduleEndWatchdog(remainingSec: Double, videoId: String, force: Boolean = false) {
        val speed = max(0.5, settings.playbackSpeed)
        val waitMs = (max(1.0, (remainingSec / speed) + 1.5) * 1000.0).toLong()
        val fireAt = System.currentTimeMillis() + waitMs
        if (!force && endWatchdogVideoId == videoId && abs(endWatchdogFireAtMs - fireAt) < 2000L) {
            return
        }
        endWatchdogJob?.cancel()
        endWatchdogVideoId = videoId
        endWatchdogFireAtMs = fireAt

        endWatchdogJob = scope.launch {
            delay(waitMs)
            if (currentTrack?.id != videoId || userExplicitlyPaused || handledEndForVideoId == videoId) return@launch
            val snap = engine.queryPlaybackSnapshot()
            if (snap != null && (snap.videoId.isEmpty() || snap.videoId == videoId)) {
                val actuallyEnded = snap.ended || snap.playerState == 0 ||
                    (snap.duration > 5.0 && snap.currentTime >= snap.duration - 1.8)
                if (!actuallyEnded && snap.playing && snap.duration > 5.0) {
                    scheduleEndWatchdog(max(0.5, snap.duration - snap.currentTime), videoId, force = true)
                    return@launch
                }
            }
            handleTrackEnded(videoId)
        }
    }

    private fun handleTrackEnded(videoId: String) {
        cancelEndWatchdog()
        val active = currentTrack ?: return
        if (videoId.isNotEmpty() && active.id != videoId) return
        if (handledEndForVideoId == active.id) return
        handledEndForVideoId = active.id

        if (settings.repeatMode == RepeatMode.ONE) {
            handledEndForVideoId = ""
            engine.resetEndedState()
            seek(0.0)
            engine.play()
            return
        }
        playNext()
    }

    fun playNext() {
        val cur = currentTrack ?: return
        if (upNextQueue.isNotEmpty()) {
            val next = if (settings.shuffleEnabled && upNextQueue.size > 1) {
                upNextQueue.removeAt((0 until upNextQueue.size).random())
            } else {
                upNextQueue.removeAt(0)
            }
            if (settings.repeatMode == RepeatMode.ALL) {
                upNextQueue.add(cur)
            }
            playTrack(next, keepQueue = true)

            if (upNextQueue.size < 3) {
                val targetId = next.id
                scope.launch {
                    val more = YouTubeSearchService.fetchRelated(targetId)
                    val existing = upNextQueue.map { it.id }.toHashSet().apply { add(targetId) }
                    val fresh = more.filter { !existing.contains(it.id) }
                    if (fresh.isNotEmpty()) {
                        upNextQueue.addAll(fresh)
                        onStateChanged?.invoke()
                    }
                }
            }
            return
        }

        val curId = cur.id
        isLoading = true
        onStateChanged?.invoke()
        nextFetchJob?.cancel()
        nextFetchJob = scope.launch {
            val related = YouTubeSearchService.fetchRelated(curId)
            if (currentTrack?.id != curId) return@launch
            if (related.isNotEmpty()) {
                upNextQueue.clear()
                upNextQueue.addAll(related.drop(1))
                playTrack(related.first(), keepQueue = true)
                return@launch
            }
            if (settings.repeatMode == RepeatMode.ALL) {
                val pool = (library.activePlaylist.tracks + library.recentTracks)
                    .filter { !it.isPlaylist && it.id != curId }
                if (pool.isNotEmpty()) {
                    upNextQueue.clear()
                    upNextQueue.addAll(pool.drop(1).take(15))
                    playTrack(pool.first(), keepQueue = true)
                    return@launch
                }
                handledEndForVideoId = ""
                engine.resetEndedState()
                seek(0.0)
                engine.play()
                isLoading = false
                onStateChanged?.invoke()
                return@launch
            }
            isLoading = false
            pause(fromUser = false)
        }
    }

    fun playPrevious() {
        val cur = currentTrack ?: return
        if (duration > 0 && currentTime > 4.0) {
            seek(0.0)
            return
        }
        if (playHistory.isNotEmpty()) {
            val prev = playHistory.removeAt(playHistory.lastIndex)
            if (cur.id != prev.id) {
                upNextQueue.removeAll { it.id == cur.id }
                upNextQueue.add(0, cur)
            }
            playTrack(prev, keepQueue = true, pushToHistory = false)
        } else {
            seek(0.0)
        }
    }

    private fun checkSponsorBlock(sec: Double) {
        if (!settings.sponsorBlockEnabled || sponsorSegments.isEmpty()) return
        val seg = sponsorSegments.firstOrNull {
            !skippedSponsorIds.contains(it.id) && sec >= it.startTime && sec < (it.endTime - 0.5)
        } ?: return
        skippedSponsorIds.add(seg.id)
        lastSkippedSegment = seg
        val target = if (duration > 0) min(duration - 0.5, seg.endTime) else seg.endTime
        seek(max(0.0, target))
        onToast?.invoke("⚡ ข้าม${seg.thaiLabel}แล้ว")
        onStateChanged?.invoke()

        sponsorHideJob?.cancel()
        sponsorHideJob = scope.launch {
            delay(10000)
            if (lastSkippedSegment?.id == seg.id) {
                lastSkippedSegment = null
                onStateChanged?.invoke()
            }
        }
    }

    fun undoLastSponsorSkip() {
        val seg = lastSkippedSegment ?: return
        sponsorHideJob?.cancel()
        skippedSponsorIds.add(seg.id)
        lastSkippedSegment = null
        seek(seg.startTime)
        onToast?.invoke("ย้อนกลับไปดู${seg.thaiLabel}")
        onStateChanged?.invoke()
    }

    private fun loadArtwork(urlStr: String) {
        artworkJob?.cancel()
        currentArtwork = null
        if (urlStr.isBlank()) return
        artworkJob = scope.launch {
            val bmp = withContext(Dispatchers.IO) {
                runCatching {
                    URL(urlStr).openStream().use { BitmapFactory.decodeStream(it) }
                }.getOrNull()
            }
            if (bmp != null) {
                currentArtwork = bmp
                MediaPlaybackService.sync(appContext)
                onStateChanged?.invoke()
            }
        }
    }
}
