package com.kongtube.car.core

import android.net.Uri
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.util.Calendar

object YouTubeSearchService {
    private const val SEARCH_URL = "https://www.youtube.com/youtubei/v1/search?prettyPrint=false"
    private const val NEXT_URL = "https://www.youtube.com/youtubei/v1/next?prettyPrint=false"
    private const val BROWSE_URL = "https://www.youtube.com/youtubei/v1/browse?prettyPrint=false"
    private const val WEB_UA =
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"
    private const val CLIENT_VERSION = "2.20260101.00.00"
    private val VID_REGEX = Regex("^[A-Za-z0-9_-]{11}$")

    data class SponsorSegment(
        val id: String,
        val startTime: Double,
        val endTime: Double,
        val category: String
    ) {
        val thaiLabel: String
            get() = when (category) {
                "sponsor" -> "ช่วงสปอนเซอร์"
                "music_offtopic" -> "ช่วงพูดนอกเรื่องใน MV"
                "intro" -> "ช่วงอินโทร"
                "outro" -> "ช่วงท้ายคลิป"
                "selfpromo" -> "ช่วงโปรโมท"
                else -> "ช่วงนอกเรื่อง"
            }
    }

    fun isValidVideoId(id: String): Boolean = id.length == 11 && VID_REGEX.matches(id)

    fun extractVideoId(raw: String): String? {
        val s = raw.trim()
        if (s.isEmpty()) return null
        if (isValidVideoId(s)) return s
        val uri = runCatching { Uri.parse(s) }.getOrNull() ?: return null
        val host = uri.host?.lowercase() ?: return null
        if (host == "youtu.be" || host.endsWith(".youtu.be")) {
            val seg = uri.pathSegments.firstOrNull() ?: return null
            return if (isValidVideoId(seg)) seg else null
        }
        if (host == "youtube.com" || host.endsWith(".youtube.com")) {
            uri.getQueryParameter("v")?.let { if (isValidVideoId(it)) return it }
            val segs = uri.pathSegments
            if (segs.size >= 2 && segs[0].lowercase() in setOf("shorts", "embed", "live", "v")) {
                if (isValidVideoId(segs[1])) return segs[1]
            }
        }
        return null
    }

    fun extractPlaylistId(raw: String): String? {
        val s = raw.trim()
        val uri = runCatching { Uri.parse(s) }.getOrNull() ?: return null
        val host = uri.host?.lowercase() ?: return null
        if (host != "youtube.com" && !host.endsWith(".youtube.com") && host != "youtu.be" && !host.endsWith(".youtu.be")) {
            return null
        }
        val list = uri.getQueryParameter("list") ?: return null
        return if (list.length >= 10) list else null
    }

    suspend fun search(query: String): List<VideoTrack> = withContext(Dispatchers.IO) {
        val trimmed = query.trim()
        if (trimmed.isEmpty()) return@withContext emptyList()
        val body = baseBody().put("query", trimmed)
        val root = postJson(SEARCH_URL, body)
        val out = mutableListOf<VideoTrack>()
        val seen = HashSet<String>()
        collectVideos(root, out, seen)
        out
    }

    suspend fun fetchRelated(videoId: String): List<VideoTrack> = withContext(Dispatchers.IO) {
        if (!isValidVideoId(videoId)) return@withContext emptyList()
        val body = baseBody().put("videoId", videoId)
        val root = runCatching { postJson(NEXT_URL, body) }.getOrNull() ?: return@withContext emptyList()
        val out = mutableListOf<VideoTrack>()
        val seen = hashSetOf(videoId)
        collectVideos(root, out, seen)
        out.filter { !it.isPlaylist }.take(20)
    }

    suspend fun fetchPlaylistTracks(playlistId: String, initialVideoId: String? = null): Pair<String, List<VideoTrack>> =
        withContext(Dispatchers.IO) {
            val authHeaders = YouTubeAuthService.buildAuthHeaders()
            val body = baseBody().put("playlistId", playlistId)
            if (initialVideoId != null && isValidVideoId(initialVideoId)) {
                body.put("videoId", initialVideoId)
            }
            val titleBox = arrayOf("YouTube Playlist")
            val tracks = mutableListOf<VideoTrack>()
            val seen = HashSet<String>()

            runCatching { postJson(NEXT_URL, body, authHeaders) }.getOrNull()?.let { root ->
                collectPlaylistVideos(root, titleBox, tracks, seen)
            }
            if (tracks.isEmpty()) {
                val bid = if (playlistId.startsWith("VL")) playlistId else "VL$playlistId"
                val bBody = baseBody().put("browseId", bid)
                runCatching { postJson(BROWSE_URL, bBody, authHeaders) }.getOrNull()?.let { root ->
                    collectVideos(root, tracks, seen)
                    tracks.removeAll { it.isPlaylist }
                }
            }
            if (tracks.isEmpty()) {
                val cookie = YouTubeAuthService.buildCookieHeader()
                if (cookie != null) {
                    fetchAuthenticatedPageData("https://www.youtube.com/playlist?list=$playlistId", cookie)?.let { root ->
                        collectVideos(root, tracks, seen)
                        tracks.removeAll { it.isPlaylist }
                    }
                }
            }
            Pair(titleBox[0], tracks)
        }

    suspend fun fetchBrowseFeed(browseId: String): List<VideoTrack> = withContext(Dispatchers.IO) {
        val authHeaders = YouTubeAuthService.buildAuthHeaders() ?: return@withContext emptyList()
        val cookie = YouTubeAuthService.buildCookieHeader() ?: return@withContext emptyList()
        val candidates = if (browseId == "FElibrary") listOf("FEplaylist_aggregation", "FElibrary") else listOf(browseId)
        val out = mutableListOf<VideoTrack>()
        val seen = HashSet<String>()

        for (bid in candidates) {
            val body = baseBody().put("browseId", bid)
            runCatching { postJson(BROWSE_URL, body, authHeaders) }.getOrNull()?.let { root ->
                collectVideos(root, out, seen)
            }
            if (out.isNotEmpty()) break
        }

        if (out.isEmpty()) {
            val fallbackUrls = when (browseId) {
                "FEsubscriptions" -> listOf("https://www.youtube.com/feed/subscriptions")
                "FEhistory" -> listOf("https://www.youtube.com/feed/history")
                "VLLL" -> listOf("https://www.youtube.com/playlist?list=LL")
                "VLWL" -> listOf("https://www.youtube.com/playlist?list=WL")
                "FElibrary" -> listOf("https://www.youtube.com/feed/playlists", "https://www.youtube.com/feed/you")
                else -> listOf("https://www.youtube.com/")
            }
            for (u in fallbackUrls) {
                fetchAuthenticatedPageData(u, cookie)?.let { root ->
                    collectVideos(root, out, seen)
                }
                if (out.isNotEmpty()) break
            }
        }

        if (browseId == "FElibrary") {
            out.filter { it.isPlaylist } + out.filter { !it.isPlaylist }
        } else {
            out
        }
    }

    suspend fun fetchLocalPersonalizedFeed(recentTracks: List<VideoTrack>): List<VideoTrack> =
        withContext(Dispatchers.IO) {
            val seeds = recentTracks.filter { !it.isPlaylist }.take(3)
            if (seeds.isEmpty()) {
                return@withContext emptyList()
            }
            val out = mutableListOf<VideoTrack>()
            val seen = seeds.map { it.id }.toHashSet()
            for (seed in seeds) {
                for (item in fetchRelated(seed.id)) {
                    if (seen.add(item.id)) out.add(item)
                }
                if (out.size >= 25) break
            }
            out
        }

    suspend fun fetchSponsorSegments(videoId: String): List<SponsorSegment> = withContext(Dispatchers.IO) {
        if (!isValidVideoId(videoId)) return@withContext emptyList()
        runCatching {
            val cats = URLEncoder.encode("[\"sponsor\",\"music_offtopic\",\"intro\",\"outro\",\"selfpromo\"]", "UTF-8")
            val url = URL("https://sponsor.ajay.app/api/skipSegments?videoID=$videoId&categories=$cats")
            val conn = (url.openConnection() as HttpURLConnection).apply {
                requestMethod = "GET"
                connectTimeout = 5000
                readTimeout = 5000
                setRequestProperty("User-Agent", "KONG_TUBE-Android/1.0")
            }
            val list = mutableListOf<SponsorSegment>()
            if (conn.responseCode == 200) {
                val text = conn.inputStream.bufferedReader().use { it.readText() }
                val arr = JSONArray(text)
                for (i in 0 until arr.length()) {
                    val entry = arr.optJSONObject(i) ?: continue
                    val seg = entry.optJSONArray("segment") ?: continue
                    val cat = entry.optString("category", "")
                    if (seg.length() >= 2 && cat.isNotEmpty()) {
                        val s = seg.optDouble(0, -1.0)
                        val e = seg.optDouble(1, -1.0)
                        if (s >= 0 && e - s >= 1.5) {
                            val uuid = entry.optString("UUID", "${cat}_${s.toInt()}_${e.toInt()}")
                            list.add(SponsorSegment(uuid, s, e, cat))
                        }
                    }
                }
            }
            conn.disconnect()
            list.sortedBy { it.startTime }
        }.getOrDefault(emptyList())
    }

    private fun baseBody(): JSONObject = JSONObject().put(
        "context",
        JSONObject().put(
            "client",
            JSONObject()
                .put("clientName", "WEB")
                .put("clientVersion", CLIENT_VERSION)
                .put("hl", "th")
                .put("gl", "TH")
        )
    )

    private fun postJson(urlStr: String, body: JSONObject, extraHeaders: Map<String, String>? = null): JSONObject {
        val conn = (URL(urlStr).openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            connectTimeout = 12000
            readTimeout = 12000
            doOutput = true
            setRequestProperty("Content-Type", "application/json")
            setRequestProperty("User-Agent", WEB_UA)
            setRequestProperty("Accept-Language", "th-TH,th;q=0.9,en-US;q=0.8")
            extraHeaders?.forEach { (k, v) -> setRequestProperty(k, v) }
        }
        conn.outputStream.use { it.write(body.toString().toByteArray(Charsets.UTF_8)) }
        val code = conn.responseCode
        val text = if (code in 200..299) {
            conn.inputStream.bufferedReader().use { it.readText() }
        } else {
            conn.disconnect()
            throw RuntimeException("HTTP $code")
        }
        conn.disconnect()
        return JSONObject(text)
    }

    private fun fetchAuthenticatedPageData(urlStr: String, cookie: String): JSONObject? = runCatching {
        val conn = (URL(urlStr).openConnection() as HttpURLConnection).apply {
            requestMethod = "GET"
            connectTimeout = 14000
            readTimeout = 14000
            setRequestProperty("User-Agent", WEB_UA)
            setRequestProperty("Accept-Language", "th-TH,th;q=0.9,en-US;q=0.8")
            setRequestProperty("Cookie", cookie)
            setRequestProperty("Referer", "https://www.youtube.com/")
        }
        val html = if (conn.responseCode in 200..299) {
            conn.inputStream.bufferedReader().use { it.readText() }
        } else {
            ""
        }
        conn.disconnect()
        val jsonStr = extractYtInitialData(html) ?: return null
        JSONObject(jsonStr)
    }.getOrNull()

    private fun extractYtInitialData(html: String): String? {
        val markers = listOf("var ytInitialData = ", "window[\"ytInitialData\"] = ", "ytInitialData = ")
        var idx = -1
        for (m in markers) {
            val pos = html.indexOf(m)
            if (pos >= 0) {
                idx = pos + m.length
                break
            }
        }
        if (idx < 0) return null
        while (idx < html.length && html[idx] != '{') idx++
        if (idx >= html.length) return null
        val start = idx
        var depth = 0
        var inStr = false
        var esc = false
        while (idx < html.length) {
            val ch = html[idx]
            if (inStr) {
                if (esc) esc = false
                else if (ch == '\\') esc = true
                else if (ch == '"') inStr = false
            } else {
                when (ch) {
                    '"' -> inStr = true
                    '{' -> depth++
                    '}' -> {
                        depth--
                        if (depth == 0) return html.substring(start, idx + 1)
                    }
                }
            }
            idx++
        }
        return null
    }

    private fun collectVideos(node: Any?, out: MutableList<VideoTrack>, seen: MutableSet<String>) {
        when (node) {
            is JSONObject -> {
                if (node.has("adSlotRenderer") || node.has("promotedSparklesWebRenderer") ||
                    node.has("promotedSparklesTextSearchRenderer") || node.has("promotedVideoRenderer") ||
                    node.has("inFeedAdLayoutRenderer") || node.has("searchPyvRenderer") ||
                    node.has("compactPromotedVideoRenderer") || node.has("bannerPromoRenderer") ||
                    node.has("statementBannerRenderer") || node.has("displayAdRenderer") ||
                    node.has("brandVideoSingletonRenderer") || node.has("videoDisplayFullButtonedAdRenderer") ||
                    node.has("reelItemRenderer") || node.has("shortsLockupViewModel")
                ) return

                val vr = node.optJSONObject("videoRenderer")
                    ?: node.optJSONObject("compactVideoRenderer")
                    ?: node.optJSONObject("gridVideoRenderer")
                    ?: node.optJSONObject("playlistVideoRenderer")
                    ?: node.optJSONObject("videoWithContextRenderer")
                if (vr != null) {
                    val vid = vr.optString("videoId", "")
                    val title = extractText(vr.optJSONObject("title")) ?: extractText(vr.optJSONObject("headline")) ?: ""
                    if (isValidVideoId(vid) && title.isNotEmpty() && seen.add(vid)) {
                        val channel = extractText(vr.optJSONObject("ownerText"))
                            ?: extractText(vr.optJSONObject("longBylineText"))
                            ?: extractText(vr.optJSONObject("shortBylineText")) ?: ""
                        val dur = extractText(vr.optJSONObject("lengthText")) ?: ""
                        val views = extractText(vr.optJSONObject("shortViewCountText")) ?: ""
                        val isLive = dur.isEmpty() && (views.contains("ดูอยู่") || views.lowercase().contains("watching"))
                        val thumb = extractThumb(vr.optJSONObject("thumbnail"))
                            ?: "https://i.ytimg.com/vi/$vid/hqdefault.jpg"
                        out.add(VideoTrack(vid, title, channel, if (isLive) "LIVE" else dur, isLive, thumb))
                    }
                    return
                }

                val pr = node.optJSONObject("playlistRenderer")
                    ?: node.optJSONObject("gridPlaylistRenderer")
                    ?: node.optJSONObject("compactPlaylistRenderer")
                    ?: node.optJSONObject("radioRenderer")
                if (pr != null) {
                    val pid = pr.optString("playlistId", "")
                    val title = extractText(pr.optJSONObject("title")) ?: ""
                    if (pid.isNotEmpty() && title.isNotEmpty() && seen.add("pl_$pid")) {
                        val ch = extractText(pr.optJSONObject("shortBylineText"))
                            ?: extractText(pr.optJSONObject("longBylineText")) ?: "YouTube Playlist"
                        val thumb = extractThumb(pr.optJSONObject("thumbnail"))
                            ?: extractThumb(pr.optJSONArray("thumbnails")?.optJSONObject(0)) ?: ""
                        out.add(VideoTrack("pl_$pid", title, ch, "Playlist", false, thumb, pid))
                    }
                    return
                }

                node.optJSONObject("lockupViewModel")?.let { lockup ->
                    parseLockup(lockup)?.let { item ->
                        if (seen.add(item.id)) out.add(item)
                    }
                    return
                }

                val keys = node.keys()
                while (keys.hasNext()) {
                    collectVideos(node.opt(keys.next()), out, seen)
                }
            }
            is JSONArray -> {
                for (i in 0 until node.length()) {
                    collectVideos(node.opt(i), out, seen)
                }
            }
        }
    }

    private fun parseLockup(lockup: JSONObject): VideoTrack? {
        val cType = lockup.optString("contentType", "")
        val cid = lockup.optString("contentId", "")
        if (cid.isEmpty()) return null
        val meta = lockup.optJSONObject("metadata")?.optJSONObject("lockupMetadataViewModel") ?: return null
        val title = meta.optJSONObject("title")?.optString("content", "") ?: ""
        if (title.isEmpty()) return null

        var ch = ""
        val rows = meta.optJSONObject("metadata")
            ?.optJSONObject("contentMetadataViewModel")
            ?.optJSONArray("metadataRows")
        if (rows != null && rows.length() > 0) {
            val parts = rows.optJSONObject(0)?.optJSONArray("metadataParts")
            if (parts != null && parts.length() > 0) {
                ch = parts.optJSONObject(0)?.optJSONObject("text")?.optString("content", "") ?: ""
            }
        }
        val thumb = findLockupThumb(lockup.opt("contentImage"))
        if (cType == "LOCKUP_CONTENT_TYPE_PLAYLIST" || cType == "LOCKUP_CONTENT_TYPE_MIX" || cType == "LOCKUP_CONTENT_TYPE_STATION") {
            return VideoTrack("pl_$cid", title, ch.ifEmpty { "YouTube Playlist" }, "Playlist", false, thumb ?: "", cid)
        }
        if (cType != "LOCKUP_CONTENT_TYPE_VIDEO" || !isValidVideoId(cid)) return null
        return VideoTrack(cid, title, ch, "", false, thumb ?: "https://i.ytimg.com/vi/$cid/hqdefault.jpg")
    }

    private fun findLockupThumb(node: Any?): String? {
        when (node) {
            is JSONObject -> {
                val sources = node.optJSONArray("sources")
                if (sources != null && sources.length() > 0) {
                    val u = sources.optJSONObject(sources.length() - 1)?.optString("url", "") ?: ""
                    if (u.startsWith("http")) return u
                }
                val keys = node.keys()
                while (keys.hasNext()) {
                    findLockupThumb(node.opt(keys.next()))?.let { return it }
                }
            }
            is JSONArray -> {
                for (i in 0 until node.length()) {
                    findLockupThumb(node.opt(i))?.let { return it }
                }
            }
        }
        return null
    }

    private fun collectPlaylistVideos(
        node: Any?,
        titleBox: Array<String>,
        tracks: MutableList<VideoTrack>,
        seen: MutableSet<String>
    ) {
        when (node) {
            is JSONObject -> {
                node.optJSONObject("playlist")?.optString("title", "")?.takeIf { it.isNotEmpty() }?.let {
                    titleBox[0] = it
                }
                node.optJSONObject("playlistPanelVideoRenderer")?.let { v ->
                    val vid = v.optString("videoId", "")
                    if (isValidVideoId(vid) && seen.add(vid)) {
                        val t = extractText(v.optJSONObject("title")) ?: vid
                        val ch = extractText(v.optJSONObject("shortBylineText"))
                            ?: extractText(v.optJSONObject("longBylineText")) ?: ""
                        val dur = extractText(v.optJSONObject("lengthText")) ?: ""
                        val thumb = extractThumb(v.optJSONObject("thumbnail"))
                            ?: "https://i.ytimg.com/vi/$vid/hqdefault.jpg"
                        tracks.add(VideoTrack(vid, t, ch, dur, false, thumb))
                    }
                    return
                }
                val keys = node.keys()
                while (keys.hasNext()) {
                    collectPlaylistVideos(node.opt(keys.next()), titleBox, tracks, seen)
                }
            }
            is JSONArray -> {
                for (i in 0 until node.length()) {
                    collectPlaylistVideos(node.opt(i), titleBox, tracks, seen)
                }
            }
        }
    }

    private fun extractText(obj: JSONObject?): String? {
        if (obj == null) return null
        val simple = obj.optString("simpleText", "")
        if (simple.isNotEmpty()) return simple
        val runs = obj.optJSONArray("runs") ?: return null
        val sb = StringBuilder()
        for (i in 0 until runs.length()) {
            sb.append(runs.optJSONObject(i)?.optString("text", "") ?: "")
        }
        return sb.toString().ifEmpty { null }
    }

    private fun extractThumb(obj: JSONObject?): String? {
        val list = obj?.optJSONArray("thumbnails") ?: return null
        if (list.length() == 0) return null
        val raw = list.optJSONObject(list.length() - 1)?.optString("url", "") ?: return null
        return if (raw.startsWith("//")) "https:$raw" else raw
    }
}
