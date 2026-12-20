package com.kongtube.car.core

import android.content.Context
import android.content.SharedPreferences
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.Calendar
import java.util.UUID

data class VideoTrack(
    val id: String,
    val title: String,
    val channel: String = "",
    val durationText: String = "",
    val isLive: Boolean = false,
    val thumbnailUrl: String = if (id.startsWith("pl_")) "" else "https://i.ytimg.com/vi/$id/hqdefault.jpg",
    val playlistId: String? = null
) {
    val isPlaylist: Boolean get() = !playlistId.isNullOrEmpty()

    fun toJson(): JSONObject = JSONObject().apply {
        put("id", id)
        put("title", title)
        put("channel", channel)
        put("durationText", durationText)
        put("isLive", isLive)
        put("thumbnailUrl", thumbnailUrl)
        if (!playlistId.isNullOrEmpty()) put("playlistId", playlistId)
    }

    companion object {
        fun fromJson(obj: JSONObject): VideoTrack {
            val id = obj.optString("id", "")
            val pid = obj.optString("playlistId", "").ifEmpty { null }
            val fallback = if (pid != null || id.startsWith("pl_")) "" else "https://i.ytimg.com/vi/$id/hqdefault.jpg"
            return VideoTrack(
                id = id,
                title = obj.optString("title", "YouTube Video"),
                channel = obj.optString("channel", ""),
                durationText = obj.optString("durationText", ""),
                isLive = obj.optBoolean("isLive", false),
                thumbnailUrl = obj.optString("thumbnailUrl", fallback).ifEmpty { fallback },
                playlistId = pid
            )
        }
    }
}

data class UserPlaylist(
    val id: String = UUID.randomUUID().toString().take(8),
    var name: String,
    val tracks: MutableList<VideoTrack> = mutableListOf()
) {
    fun toJson(): JSONObject = JSONObject().apply {
        put("id", id)
        put("name", name)
        val arr = JSONArray()
        tracks.forEach { arr.put(it.toJson()) }
        put("tracks", arr)
    }

    companion object {
        fun fromJson(obj: JSONObject): UserPlaylist {
            val list = mutableListOf<VideoTrack>()
            val arr = obj.optJSONArray("tracks")
            if (arr != null) {
                for (i in 0 until arr.length()) {
                    arr.optJSONObject(i)?.let { list.add(VideoTrack.fromJson(it)) }
                }
            }
            return UserPlaylist(
                id = obj.optString("id", UUID.randomUUID().toString().take(8)),
                name = obj.optString("name", "เพลงโปรด"),
                tracks = list
            )
        }
    }
}

enum class RepeatMode(val code: String, val thaiLabel: String) {
    OFF("off", "ปิดการเล่นซ้ำ"),
    ALL("all", "เล่นซ้ำทั้งลิสต์"),
    ONE("one", "เล่นซ้ำเพลงนี้เพลงเดียว");

    fun next(): RepeatMode = when (this) {
        OFF -> ALL
        ALL -> ONE
        ONE -> OFF
    }

    companion object {
        fun fromCode(code: String?): RepeatMode = entries.firstOrNull { it.code == code } ?: ALL
    }
}

data class MusicCategory(
    val id: String,
    val title: String,
    val type: Type,
    val query: String = ""
) {
    enum class Type { FOR_YOU, YT_HISTORY, YT_LIKED, YT_LIBRARY, SEARCH }

    companion object {
        val FOR_YOU = MusicCategory("for_you", "✨ สำหรับคุณ", Type.FOR_YOU)
        val YT_HISTORY = MusicCategory("yt_history", "🕒 ประวัติ YouTube", Type.YT_HISTORY)
        val YT_LIKED = MusicCategory("yt_liked", "❤️ ที่ถูกใจ", Type.YT_LIKED)
        val YT_LIBRARY = MusicCategory("yt_library", "🎵 เพลย์ลิสต์ YT", Type.YT_LIBRARY)

        fun categories(signedIn: Boolean): List<MusicCategory> {
            val year = Calendar.getInstance().get(Calendar.YEAR)
            val list = mutableListOf(FOR_YOU)
            if (signedIn) {
                list.addAll(listOf(YT_HISTORY, YT_LIKED, YT_LIBRARY))
            }
            list.addAll(
                listOf(
                    MusicCategory("thai", "🔥 เพลงไทยฮิต", Type.SEARCH, "เพลงไทย ฮิต ใหม่ล่าสุด $year"),
                    MusicCategory("car", "🚗 เพลงขับรถ", Type.SEARCH, "เพลงฟังขับรถ เพลินๆ รวมเพลงฮิต $year"),
                    MusicCategory("pop", "🌐 สากลฮิต", Type.SEARCH, "top pop hits music $year"),
                    MusicCategory("lofi", "🎧 Lo-Fi / ชิล", Type.SEARCH, "lofi hip hop chill beats"),
                    MusicCategory("kpop", "⚡ K-Pop", Type.SEARCH, "kpop hits playlist $year"),
                    MusicCategory("hiphop", "🎤 Hip-Hop", Type.SEARCH, "thai hip hop rap music"),
                    MusicCategory("edm", "🔊 EDM Bass", Type.SEARCH, "edm car music bass boosted mix")
                )
            )
            return list
        }
    }
}

class AppSettings(context: Context) {
    private val prefs: SharedPreferences = context.getSharedPreferences("kongtube_car_prefs", Context.MODE_PRIVATE)

    var audioOnlyMode: Boolean
        get() = prefs.getBoolean("audio_only", false)
        set(value) = prefs.edit().putBoolean("audio_only", value).apply()

    var shuffleEnabled: Boolean
        get() = prefs.getBoolean("shuffle", false)
        set(value) = prefs.edit().putBoolean("shuffle", value).apply()

    var repeatMode: RepeatMode
        get() = RepeatMode.fromCode(prefs.getString("repeat_mode", RepeatMode.ALL.code))
        set(value) = prefs.edit().putString("repeat_mode", value.code).apply()

    var playbackSpeed: Double
        get() = prefs.getFloat("speed", 1.0f).toDouble().coerceIn(0.5, 2.0)
        set(value) = prefs.edit().putFloat("speed", value.toFloat().coerceIn(0.5f, 2.0f)).apply()

    var sponsorBlockEnabled: Boolean
        get() = prefs.getBoolean("sponsor_block", true)
        set(value) = prefs.edit().putBoolean("sponsor_block", value).apply()

    var keepScreenOn: Boolean
        get() = prefs.getBoolean("keep_screen_on", true)
        set(value) = prefs.edit().putBoolean("keep_screen_on", value).apply()
}

class LibraryStore(context: Context) {
    private val dir = File(context.filesDir, "kongtube_v1").apply { mkdirs() }
    private val playlistsFile = File(dir, "playlists.json")
    private val historyFile = File(dir, "history.json")
    private val prefs = context.getSharedPreferences("kongtube_car_lib", Context.MODE_PRIVATE)

    val playlists: MutableList<UserPlaylist> = mutableListOf()
    val recentTracks: MutableList<VideoTrack> = mutableListOf()
    var activePlaylistId: String = ""
        private set

    var onChanged: (() -> Unit)? = null

    init {
        load()
    }

    val activePlaylist: UserPlaylist
        get() = playlists.firstOrNull { it.id == activePlaylistId }
            ?: playlists.firstOrNull()
            ?: UserPlaylist(name = "เพลงโปรด").also { playlists.add(it); activePlaylistId = it.id }

    private fun load() {
        playlists.clear()
        if (playlistsFile.exists()) {
            runCatching {
                val arr = JSONArray(playlistsFile.readText())
                for (i in 0 until arr.length()) {
                    arr.optJSONObject(i)?.let { playlists.add(UserPlaylist.fromJson(it)) }
                }
            }
        }
        if (playlists.isEmpty()) {
            playlists.add(UserPlaylist(name = "เพลงโปรด"))
            savePlaylists()
        }
        val savedId = prefs.getString("active_pl_id", "") ?: ""
        activePlaylistId = if (playlists.any { it.id == savedId }) savedId else playlists.first().id

        recentTracks.clear()
        if (historyFile.exists()) {
            runCatching {
                val arr = JSONArray(historyFile.readText())
                for (i in 0 until arr.length()) {
                    arr.optJSONObject(i)?.let { recentTracks.add(VideoTrack.fromJson(it)) }
                }
            }
        }
    }

    private fun savePlaylists() {
        prefs.edit().putString("active_pl_id", activePlaylistId).apply()
        runCatching {
            val arr = JSONArray()
            playlists.forEach { arr.put(it.toJson()) }
            playlistsFile.writeText(arr.toString())
        }
        onChanged?.invoke()
    }

    private fun saveHistory() {
        runCatching {
            val arr = JSONArray()
            recentTracks.forEach { arr.put(it.toJson()) }
            historyFile.writeText(arr.toString())
        }
        onChanged?.invoke()
    }

    fun selectPlaylist(id: String) {
        if (playlists.any { it.id == id }) {
            activePlaylistId = id
            savePlaylists()
        }
    }

    fun createPlaylist(name: String, tracks: List<VideoTrack> = emptyList()) {
        val clean = name.trim()
        if (clean.isEmpty()) return
        val pl = UserPlaylist(name = clean, tracks = tracks.toMutableList())
        playlists.add(pl)
        activePlaylistId = pl.id
        savePlaylists()
    }

    fun deleteActivePlaylist(): Boolean {
        if (playlists.size <= 1) return false
        playlists.removeAll { it.id == activePlaylistId }
        activePlaylistId = playlists.first().id
        savePlaylists()
        return true
    }

    fun toggleSaveTrack(track: VideoTrack): Boolean {
        if (track.isPlaylist) return false
        val pl = activePlaylist
        val idx = pl.tracks.indexOfFirst { it.id == track.id }
        return if (idx >= 0) {
            pl.tracks.removeAt(idx)
            savePlaylists()
            false
        } else {
            pl.tracks.add(track)
            savePlaylists()
            true
        }
    }

    fun removeTrackFromActive(trackId: String) {
        activePlaylist.tracks.removeAll { it.id == trackId }
        savePlaylists()
    }

    fun isSaved(trackId: String): Boolean = activePlaylist.tracks.any { it.id == trackId }

    fun recordHistory(track: VideoTrack) {
        if (track.isPlaylist || track.id.length != 11) return
        recentTracks.removeAll { it.id == track.id }
        recentTracks.add(0, track)
        while (recentTracks.size > 30) {
            recentTracks.removeAt(recentTracks.lastIndex)
        }
        saveHistory()
    }

    fun clearHistory() {
        recentTracks.clear()
        saveHistory()
    }
}
