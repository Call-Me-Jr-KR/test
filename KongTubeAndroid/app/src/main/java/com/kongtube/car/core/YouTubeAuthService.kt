package com.kongtube.car.core

import android.webkit.CookieManager
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest

object YouTubeAuthService {
    @Volatile
    var isSignedIn: Boolean = false
        private set

    @Volatile
    var accountName: String = ""
        private set

    @Volatile
    var accountHandle: String = ""
        private set

    private const val ORIGIN = "https://www.youtube.com"
    private const val WEB_UA =
        "Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36"

    private fun parseCookies(): Map<String, String> {
        val cm = runCatching { CookieManager.getInstance() }.getOrNull() ?: return emptyMap()
        val combined = listOfNotNull(
            cm.getCookie("https://www.youtube.com"),
            cm.getCookie("https://m.youtube.com"),
            cm.getCookie("https://youtube.com")
        ).joinToString("; ")
        if (combined.isBlank()) return emptyMap()
        val map = LinkedHashMap<String, String>()
        for (part in combined.split(";")) {
            val idx = part.indexOf('=')
            if (idx > 0) {
                val k = part.substring(0, idx).trim()
                val v = part.substring(idx + 1).trim()
                if (k.isNotEmpty() && v.isNotEmpty()) {
                    map[k] = v
                }
            }
        }
        return map
    }

    fun buildCookieHeader(): String? {
        val map = parseCookies()
        if (map.isEmpty()) return null
        val sapisid = map["SAPISID"] ?: map["__Secure-3PAPISID"] ?: map["__Secure-1PAPISID"]
        if (sapisid.isNullOrEmpty()) return null
        return map.entries.joinToString("; ") { "${it.key}=${it.value}" }
    }

    fun buildAuthHeaders(): Map<String, String>? {
        val map = parseCookies()
        val sapisid = map["SAPISID"] ?: map["__Secure-3PAPISID"] ?: map["__Secure-1PAPISID"] ?: return null
        val cookieHeader = map.entries.joinToString("; ") { "${it.key}=${it.value}" }
        val ts = System.currentTimeMillis() / 1000L
        val authParts = mutableListOf<String>()
        authParts.add("SAPISIDHASH ${ts}_${sha1("$ts $sapisid $ORIGIN")}")
        map["__Secure-1PAPISID"]?.let {
            authParts.add("SAPISID1PHASH ${ts}_${sha1("$ts $it $ORIGIN")}")
        }
        map["__Secure-3PAPISID"]?.let {
            authParts.add("SAPISID3PHASH ${ts}_${sha1("$ts $it $ORIGIN")}")
        }
        return mapOf(
            "Cookie" to cookieHeader,
            "Authorization" to authParts.joinToString(" "),
            "Origin" to ORIGIN,
            "Referer" to "$ORIGIN/",
            "X-Origin" to ORIGIN,
            "X-YouTube-Client-Name" to "1",
            "X-YouTube-Client-Version" to "2.20260101.00.00"
        )
    }

    suspend fun refreshAuthState(): Boolean = withContext(Dispatchers.IO) {
        val headers = buildAuthHeaders()
        if (headers == null) {
            isSignedIn = false
            accountName = ""
            accountHandle = ""
            return@withContext false
        }
        isSignedIn = true
        runCatching {
            val body = JSONObject().apply {
                put(
                    "context",
                    JSONObject().put(
                        "client",
                        JSONObject()
                            .put("clientName", "WEB")
                            .put("clientVersion", "2.20260101.00.00")
                            .put("hl", "th")
                            .put("gl", "TH")
                    )
                )
            }
            val conn = (URL("https://www.youtube.com/youtubei/v1/account/account_menu?prettyPrint=false")
                .openConnection() as HttpURLConnection).apply {
                requestMethod = "POST"
                connectTimeout = 8000
                readTimeout = 8000
                doOutput = true
                setRequestProperty("Content-Type", "application/json")
                setRequestProperty("User-Agent", WEB_UA)
                headers.forEach { (k, v) -> setRequestProperty(k, v) }
            }
            conn.outputStream.use { it.write(body.toString().toByteArray(Charsets.UTF_8)) }
            if (conn.responseCode in 200..299) {
                val resp = conn.inputStream.bufferedReader().use { it.readText() }
                val root = JSONObject(resp)
                val header = findFirstObject(root, "activeAccountHeaderRenderer")
                if (header != null) {
                    accountName = extractText(header.optJSONObject("accountName")) ?: "บัญชี YouTube"
                    accountHandle = extractText(header.optJSONObject("channelHandle"))
                        ?: extractText(header.optJSONObject("email")) ?: ""
                }
            }
            conn.disconnect()
        }
        isSignedIn
    }

    fun signOut() {
        runCatching {
            val cm = CookieManager.getInstance()
            cm.removeAllCookies(null)
            cm.flush()
        }
        isSignedIn = false
        accountName = ""
        accountHandle = ""
    }

    private fun sha1(input: String): String {
        val bytes = MessageDigest.getInstance("SHA-1").digest(input.toByteArray(Charsets.UTF_8))
        return bytes.joinToString("") { "%02x".format(it) }
    }

    private fun findFirstObject(node: Any?, key: String): JSONObject? {
        when (node) {
            is JSONObject -> {
                if (node.has(key)) return node.optJSONObject(key)
                val it = node.keys()
                while (it.hasNext()) {
                    val k = it.next()
                    val hit = findFirstObject(node.opt(k), key)
                    if (hit != null) return hit
                }
            }
            is org.json.JSONArray -> {
                for (i in 0 until node.length()) {
                    val hit = findFirstObject(node.opt(i), key)
                    if (hit != null) return hit
                }
            }
        }
        return null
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
}
