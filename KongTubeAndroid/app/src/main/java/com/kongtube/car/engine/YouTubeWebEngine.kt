package com.kongtube.car.engine

import android.annotation.SuppressLint
import android.content.Context
import android.content.MutableContextWrapper
import android.graphics.Color
import android.os.Handler
import android.os.Looper
import android.view.View
import android.view.ViewGroup
import android.webkit.CookieManager
import android.webkit.JavascriptInterface
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import org.json.JSONObject
import java.io.ByteArrayInputStream
import kotlin.coroutines.resume

/**
 * Custom WebView that keeps Chromium media playback alive when the user switches to
 * Google Maps / Waze on an Android car head unit!
 */
class BackgroundPlayWebView(context: Context) : WebView(context) {
    @Volatile
    var keepPlayingInBackground: Boolean = true

    override fun onWindowVisibilityChanged(visibility: Int) {
        if (keepPlayingInBackground && visibility != View.VISIBLE) {
            super.onWindowVisibilityChanged(View.VISIBLE)
        } else {
            super.onWindowVisibilityChanged(visibility)
        }
    }
}

class YouTubeWebEngine(appContext: Context) {
    data class PlaybackSnapshot(
        val playing: Boolean,
        val ended: Boolean,
        val playerState: Int,
        val currentTime: Double,
        val duration: Double,
        val videoId: String
    )

    private val mainHandler = Handler(Looper.getMainLooper())
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val contextWrapper = MutableContextWrapper(appContext.applicationContext)

    val webView: BackgroundPlayWebView

    var onStateUpdate: ((playing: Boolean, cur: Double, dur: Double, vid: String, title: String) -> Unit)? = null
    var onTrackEnded: ((videoId: String) -> Unit)? = null
    var onLoadError: ((String) -> Unit)? = null

    private var hasLoadedYouTubeOrigin = false
    private var activeVideoId: String = ""
    private var desiredSpeed: Double = 1.0
    private var activeTrackConfirmedPlaying = false
    private var userPausedEngine = false
    private var loadFallbackJob: Job? = null

    companion object {
        private const val MOBILE_CHROME_UA =
            "Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36"

        private val BLOCKED_URL_PATTERNS = listOf(
            "doubleclick.net/",
            "googlesyndication.com/",
            "googleadservices.com/",
            "adservice.google.",
            "s0.2mdn.net/",
            "google-analytics.com/",
            "imasdk.googleapis.com/",
            "youtube.com/pagead/",
            "youtube.com/pcs/activeview",
            "youtube.com/api/stats/ads",
            "youtube.com/ptracking",
            "youtube.com/youtubei/v1/log_event"
        )

        private val STUB_JSON_PATTERNS = listOf(
            "youtube.com/youtubei/v1/ad_break",
            "youtube.com/get_midroll_info"
        )
    }

    init {
        webView = createWebView()
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun createWebView(): BackgroundPlayWebView {
        val wv = BackgroundPlayWebView(contextWrapper)
        wv.setBackgroundColor(Color.BLACK)
        wv.isVerticalScrollBarEnabled = false
        wv.isHorizontalScrollBarEnabled = false

        val s = wv.settings
        s.javaScriptEnabled = true
        s.domStorageEnabled = true
        s.databaseEnabled = true
        s.mediaPlaybackRequiresUserGesture = false
        s.mixedContentMode = WebSettings.MIXED_CONTENT_ALWAYS_ALLOW
        s.userAgentString = MOBILE_CHROME_UA
        s.useWideViewPort = true
        s.loadWithOverviewMode = true
        s.cacheMode = WebSettings.LOAD_DEFAULT
        s.setSupportMultipleWindows(false)

        runCatching {
            val cm = CookieManager.getInstance()
            cm.setAcceptCookie(true)
            cm.setAcceptThirdPartyCookies(wv, true)
        }

        wv.addJavascriptInterface(JsBridge(), "KongAndroid")
        wv.webChromeClient = WebChromeClient()
        wv.webViewClient = object : WebViewClient() {
            override fun shouldInterceptRequest(view: WebView?, request: WebResourceRequest?): WebResourceResponse? {
                val url = request?.url?.toString()?.lowercase() ?: return null
                for (pat in STUB_JSON_PATTERNS) {
                    if (url.contains(pat)) {
                        return WebResourceResponse(
                            "application/json",
                            "utf-8",
                            200,
                            "OK",
                            mapOf(
                                "Access-Control-Allow-Origin" to "https://m.youtube.com",
                                "Access-Control-Allow-Credentials" to "true"
                            ),
                            ByteArrayInputStream("{}".toByteArray(Charsets.UTF_8))
                        )
                    }
                }
                for (pat in BLOCKED_URL_PATTERNS) {
                    if (url.contains(pat)) {
                        return WebResourceResponse("text/plain", "utf-8", ByteArrayInputStream(ByteArray(0)))
                    }
                }
                return super.shouldInterceptRequest(view, request)
            }

            override fun onPageStarted(view: WebView?, url: String?, favicon: android.graphics.Bitmap?) {
                super.onPageStarted(view, url, favicon)
                if (url?.lowercase()?.contains("youtube.com") == true) {
                    view?.evaluateJavascript(INJECTED_JS, null)
                }
            }

            override fun onPageFinished(view: WebView?, url: String?) {
                super.onPageFinished(view, url)
                if (url?.lowercase()?.contains("youtube.com") == true) {
                    hasLoadedYouTubeOrigin = true
                    view?.evaluateJavascript(INJECTED_JS, null)
                    val safeId = activeVideoId.replace("'", "")
                    if (safeId.isNotEmpty()) {
                        view?.evaluateJavascript("window.__kongKickstart && window.__kongKickstart($desiredSpeed, '$safeId');", null)
                    }
                }
            }

            override fun shouldOverrideUrlLoading(view: WebView?, request: WebResourceRequest?): Boolean {
                val u = request?.url?.toString()?.lowercase() ?: return false
                // Keep all playback inside m.youtube.com; block intents to external YouTube app
                if (!u.startsWith("http://") && !u.startsWith("https://")) return true
                return false
            }
        }
        return wv
    }

    fun attachTo(container: ViewGroup) {
        contextWrapper.baseContext = container.context
        val parent = webView.parent as? ViewGroup
        if (parent === container) return
        parent?.removeView(webView)
        container.addView(
            webView,
            ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
        )
    }

    fun detachFrom(container: ViewGroup) {
        if (webView.parent === container) {
            container.removeView(webView)
        }
    }

    fun loadVideo(videoId: String, speed: Double) {
        activeVideoId = videoId
        desiredSpeed = speed
        activeTrackConfirmedPlaying = false
        userPausedEngine = false
        webView.keepPlayingInBackground = true
        val safeId = videoId.replace("'", "")

        scheduleLoadFallbackWatchdog(safeId, speed)

        val currentUrl = webView.url?.lowercase() ?: ""
        if (hasLoadedYouTubeOrigin && currentUrl.contains("youtube.com")) {
            val js = "window.__kongLoadVideo ? window.__kongLoadVideo('$safeId', $speed) : false;"
            webView.evaluateJavascript(js) { res ->
                if (activeVideoId != safeId) return@evaluateJavascript
                val ok = res?.trim() == "true"
                if (!ok) {
                    loadWatchPageDirectly(safeId)
                }
            }
        } else {
            loadWatchPageDirectly(safeId)
        }
    }

    private fun scheduleLoadFallbackWatchdog(videoId: String, speed: Double) {
        loadFallbackJob?.cancel()
        loadFallbackJob = scope.launch {
            delay(3200)
            if (activeVideoId != videoId || activeTrackConfirmedPlaying || userPausedEngine) return@launch
            webView.evaluateJavascript("window.__kongVerifyOrNavigate && window.__kongVerifyOrNavigate('$videoId', $speed);", null)

            delay(3800)
            if (activeVideoId != videoId || activeTrackConfirmedPlaying || userPausedEngine) return@launch
            loadWatchPageDirectly(videoId)

            delay(4500)
            if (activeVideoId != videoId || activeTrackConfirmedPlaying || userPausedEngine) return@launch
            webView.evaluateJavascript("window.__kongForcePlay && window.__kongForcePlay($speed);", null)
        }
    }

    private fun loadWatchPageDirectly(videoId: String) {
        webView.loadUrl("https://m.youtube.com/watch?v=$videoId", mapOf("Referer" to "https://m.youtube.com/"))
    }

    fun play() {
        userPausedEngine = false
        webView.keepPlayingInBackground = true
        webView.evaluateJavascript("window.__kongCmd && window.__kongCmd('play', $desiredSpeed);", null)
    }

    fun pause() {
        userPausedEngine = true
        loadFallbackJob?.cancel()
        webView.evaluateJavascript("window.__kongCmd && window.__kongCmd('pause', $desiredSpeed);", null)
    }

    fun seek(seconds: Double) {
        if (!seconds.isFinite() || seconds < 0) return
        webView.evaluateJavascript("window.__kongSeek && window.__kongSeek($seconds);", null)
    }

    fun resetEndedState() {
        webView.evaluateJavascript("window.__kongResetEnded && window.__kongResetEnded();", null)
    }

    fun setPlaybackSpeed(speed: Double) {
        desiredSpeed = speed
        webView.evaluateJavascript("window.__kongSetSpeed && window.__kongSetSpeed($speed);", null)
    }

    fun setVolumeDuck(ducked: Boolean) {
        val vol = if (ducked) 0.25 else 1.0
        webView.evaluateJavascript("window.__kongSetVolume && window.__kongSetVolume($vol);", null)
    }

    suspend fun queryPlaybackSnapshot(): PlaybackSnapshot? = suspendCancellableCoroutine { cont ->
        mainHandler.post {
            webView.evaluateJavascript("window.__kongSnapshot ? JSON.stringify(window.__kongSnapshot()) : '';") { raw ->
                if (!cont.isActive) return@evaluateJavascript
                val parsed = runCatching {
                    if (raw.isNullOrBlank() || raw == "null" || raw == "\"\"") return@runCatching null
                    // evaluateJavascript wraps string return values in JSON quotes
                    val unwrapped = if (raw.startsWith("\"")) JSONObject("{\"v\":$raw}").getString("v") else raw
                    val obj = JSONObject(unwrapped)
                    PlaybackSnapshot(
                        playing = obj.optBoolean("playing", false),
                        ended = obj.optBoolean("ended", false),
                        playerState = obj.optInt("playerState", -1),
                        currentTime = obj.optDouble("currentTime", 0.0),
                        duration = obj.optDouble("duration", 0.0),
                        videoId = obj.optString("videoId", "")
                    )
                }.getOrNull()
                cont.resume(parsed)
            }
        }
    }

    fun clearCache() {
        webView.clearCache(true)
    }

    private inner class JsBridge {
        @JavascriptInterface
        fun post(jsonStr: String) {
            mainHandler.post {
                runCatching {
                    val obj = JSONObject(jsonStr)
                    when (obj.optString("type")) {
                        "state" -> {
                            val playing = obj.optBoolean("playing", false)
                            val cur = obj.optDouble("currentTime", 0.0)
                            val dur = obj.optDouble("duration", 0.0)
                            val vid = obj.optString("videoId", "")
                            val title = obj.optString("title", "")
                            if (playing && (vid.isEmpty() || vid == activeVideoId) && cur > 0.05) {
                                activeTrackConfirmedPlaying = true
                                loadFallbackJob?.cancel()
                            }
                            onStateUpdate?.invoke(playing, cur, dur, vid, title)
                        }
                        "ended" -> {
                            val vid = obj.optString("videoId", activeVideoId)
                            onTrackEnded?.invoke(vid)
                        }
                        else -> Unit
                    }
                }
            }
        }
    }

    private val INJECTED_JS = """
(function() {
  if (window.__kongAndroidInstalled) return;
  window.__kongAndroidInstalled = true;

  var userPaused = false;
  var desiredSpeed = 1.0;
  var desiredVolume = 1.0;
  var targetVideoId = '';
  var endedSentForId = '';
  var loadStartedAt = 0;
  var startupGuardUntil = 0;
  var hasProgressedForTarget = false;
  var kickstartTimer = null;
  var wasAdPlaying = false;

  function post(payload) {
    try {
      if (window.KongAndroid && typeof window.KongAndroid.post === 'function') {
        window.KongAndroid.post(JSON.stringify(payload));
      }
    } catch (e) {}
  }

  // Keep YouTube playing when car head unit switches to Google Maps!
  try {
    Object.defineProperty(document, 'hidden', { get: function() { return false; }, configurable: true });
    Object.defineProperty(document, 'visibilityState', { get: function() { return 'visible'; }, configurable: true });
    var blockVis = function(e) { e.stopImmediatePropagation(); };
    document.addEventListener('visibilitychange', blockVis, true);
    window.addEventListener('pagehide', blockVis, true);
  } catch (e) {}

  // Deep Recursive JSON Ad & Anti-AdBlock Pruner + ytInitialPlayerResponse Trap + Fetch/XHR Interceptors
  var AD_KEYS = [
    'adPlacements',
    'playerAds',
    'adSlots',
    'adBreakHeartbeatParams',
    'adBreakParams',
    'adSafetyReason',
    'bkaEnforcementMessageViewModel',
    'enforcementMessageViewModel'
  ];

  function stripAdsDeep(obj, depth) {
    if (!obj || typeof obj !== 'object' || depth > 4) return obj;
    try {
      if (Array.isArray(obj)) {
        if (obj.length > 20) return obj;
        for (var i = 0; i < obj.length; i++) {
          if (obj[i] && typeof obj[i] === 'object') stripAdsDeep(obj[i], depth + 1);
        }
        return obj;
      }
      for (var k = 0; k < AD_KEYS.length; k++) {
        if (AD_KEYS[k] in obj) {
          try { delete obj[AD_KEYS[k]]; } catch (e) {}
        }
      }
      var nested = ['playerResponse', 'response', 'auxiliaryUi', 'messageRenderers'];
      for (var n = 0; n < nested.length; n++) {
        var child = obj[nested[n]];
        if (child && typeof child === 'object') stripAdsDeep(child, depth + 1);
      }
    } catch (e) {}
    return obj;
  }

  // Trap initial HTML inline ytInitialPlayerResponse BEFORE YouTube's player reads it
  // (Keep ytInitialData untouched so m.youtube.com SPA navigation is never affected)
  try {
    var _storedPlayerResp = window.ytInitialPlayerResponse;
    if (_storedPlayerResp && typeof _storedPlayerResp === 'object') stripAdsDeep(_storedPlayerResp, 0);
    Object.defineProperty(window, 'ytInitialPlayerResponse', {
      configurable: true,
      get: function() { return _storedPlayerResp; },
      set: function(val) {
        _storedPlayerResp = (val && typeof val === 'object') ? stripAdsDeep(val, 0) : val;
      }
    });
  } catch (e) {}

  function isMidrollBreakUrl(url) {
    return !!(url && (url.indexOf('/youtubei/v1/ad_break') !== -1 || url.indexOf('/get_midroll_info') !== -1));
  }

  try {
    var origFetch = window.fetch;
    if (origFetch) {
      window.fetch = function(input, init) {
        var url = (typeof input === 'string') ? input : (input && input.url ? input.url : '');
        if (isMidrollBreakUrl(url)) {
          return Promise.resolve(new Response('{}', {
            status: 200,
            statusText: 'OK',
            headers: { 'Content-Type': 'application/json' }
          }));
        }
        var p = origFetch.apply(this, arguments);
        if (url && (url.indexOf('/youtubei/v1/player') !== -1 || url.indexOf('/youtubei/v1/next') !== -1)) {
          return p.then(function(resp) {
            try {
              if (!resp || !resp.ok || resp.status === 204) return resp;
              var clone = resp.clone();
              return clone.json().then(function(json) {
                stripAdsDeep(json, 0);
                var cleanHeaders = new Headers(resp.headers);
                cleanHeaders.delete('content-encoding');
                cleanHeaders.delete('content-length');
                return new Response(JSON.stringify(json), {
                  status: resp.status,
                  statusText: resp.statusText,
                  headers: cleanHeaders
                });
              }).catch(function() { return resp; });
            } catch (e) { return resp; }
          });
        }
        return p;
      };
    }
  } catch (e) {}

  try {
    var origXhrOpen = XMLHttpRequest.prototype.open;
    var origXhrSend = XMLHttpRequest.prototype.send;
    XMLHttpRequest.prototype.open = function(method, url) {
      this.__kongUrl = (typeof url === 'string') ? url : '';
      return origXhrOpen.apply(this, arguments);
    };
    XMLHttpRequest.prototype.send = function() {
      if (isMidrollBreakUrl(this.__kongUrl)) {
        var xhr = this;
        setTimeout(function() {
          try {
            var isJsonType = (xhr.responseType === 'json');
            Object.defineProperty(xhr, 'readyState', { value: 4, configurable: true });
            Object.defineProperty(xhr, 'status', { value: 200, configurable: true });
            Object.defineProperty(xhr, 'statusText', { value: 'OK', configurable: true });
            if (!isJsonType) {
              Object.defineProperty(xhr, 'responseText', { value: '{}', configurable: true });
            }
            Object.defineProperty(xhr, 'response', { value: isJsonType ? {} : '{}', configurable: true });
            if (typeof xhr.onreadystatechange === 'function') xhr.onreadystatechange();
            xhr.dispatchEvent(new Event('readystatechange'));
            if (typeof xhr.onload === 'function') xhr.onload();
            xhr.dispatchEvent(new Event('load'));
            if (typeof xhr.onloadend === 'function') xhr.onloadend();
            xhr.dispatchEvent(new Event('loadend'));
          } catch (e) {}
        }, 0);
        return;
      }
      return origXhrSend.apply(this, arguments);
    };
  } catch (e) {}

  try {
    var origParse = JSON.parse;
    JSON.parse = function(text, reviver) {
      var res = origParse.apply(this, arguments);
      if (res && typeof res === 'object') {
        if (Array.isArray(res)) {
          if (res.length > 0 && res.length <= 10) stripAdsDeep(res, 0);
        } else if (res.adPlacements || res.playerAds || res.adSlots || res.playerResponse || res.auxiliaryUi) {
          stripAdsDeep(res, 0);
        }
      }
      return res;
    };
  } catch (e) {}

  function injectCleanCSS() {
    if (document.getElementById('kong-clean-css')) return;
    var style = document.createElement('style');
    style.id = 'kong-clean-css';
    style.textContent = [
      'html, body { background: #000 !important; margin: 0 !important; padding: 0 !important; overflow: hidden !important; height: 100% !important; width: 100% !important; }',
      'ytm-mobile-topbar-renderer, ytm-pivot-bar-renderer, ytm-single-column-watch-next-results-renderer, ytm-item-section-renderer, ytm-mealbar-promo-renderer, ytm-promoted-sparkles-web-renderer, ytm-promoted-sparkles-text-search-renderer, ytm-ad-slot-renderer, ytm-companion-slot-renderer, ytm-product-shelf-renderer, ytm-enforcement-message-view-model, ytd-enforcement-message-view-model, .ytp-ad-overlay-container, .ytp-ad-message-container, .ytp-ad-pause-overlay, .ytp-ad-image-overlay, .ytp-ad-action-interstitial, .ytp-ad-survey-player-overlay, .ytp-ad-visit-advertiser-button, .ytp-ad-persistent-progress-bar-container, .ytp-pause-overlay, .ytp-suggested-action, .ytp-suggested-action-badge, .ytp-cards-teaser, .ytm-autonav-bar, tp-yt-paper-dialog, ytm-upsell-dialog-renderer { display: none !important; opacity: 0 !important; pointer-events: none !important; }',
      '#player-container-id, .player-container, #movie_player, .html5-video-player, .html5-video-container, video.html5-main-video { position: fixed !important; top: 0 !important; left: 0 !important; width: 100vw !important; height: 100vh !important; max-width: 100vw !important; max-height: 100vh !important; background: #000 !important; object-fit: contain !important; z-index: 9999 !important; }'
    ].join('\n');
    (document.head || document.documentElement).appendChild(style);
  }

  function getVideo() {
    return document.querySelector('video.html5-main-video') || document.querySelector('video');
  }

  function getPlayer() {
    return document.getElementById('movie_player');
  }

  function getPlayerState(mp) {
    try {
      if (mp && typeof mp.getPlayerState === 'function') {
        var st = mp.getPlayerState();
        if (typeof st === 'number') return st;
      }
    } catch (e) {}
    return -1;
  }

  function disableAutonav(mp) {
    try { if (mp && typeof mp.setAutonav === 'function') mp.setAutonav(false); } catch (e) {}
  }

  function livePlayerVideoId() {
    try {
      var mp = getPlayer();
      if (mp && typeof mp.getVideoData === 'function') {
        var vd = mp.getVideoData();
        if (vd && vd.video_id && vd.video_id.length === 11) return vd.video_id;
      }
    } catch (e) {}
    return '';
  }

  function currentUrlVideoId() {
    var live = livePlayerVideoId();
    if (live) return live;
    if (targetVideoId && targetVideoId.length === 11) return targetVideoId;
    try {
      var m = location.href.match(/[?&]v=([A-Za-z0-9_-]{11})/);
      if (m) return m[1];
    } catch (e) {}
    return targetVideoId || '';
  }

  var AD_SKIP_SELECTORS = '.ytp-ad-skip-button, .ytp-ad-skip-button-modern, .ytp-skip-ad-button, .ytp-ad-skip-button-slot button, [id^="skip-button"] button, button.ytp-skip-ad-button';

  function isAdPlaying() {
    var mp = getPlayer();
    if (mp && (mp.classList.contains('ad-showing') || mp.classList.contains('ad-interrupting'))) return true;
    var skipBtn = document.querySelector(AD_SKIP_SELECTORS);
    if (skipBtn) {
      var r = skipBtn.getBoundingClientRect();
      if (r && r.width > 10 && r.height > 10) return true;
    }
    return false;
  }

  function safePlay(v, mp, preferPlayer) {
    if (userPaused) return;
    if (!v) v = getVideo();
    if (!mp) mp = getPlayer();
    if (v) {
      v.setAttribute('playsinline', '');
      v.playsInline = true;
      if (!isAdPlaying()) {
        try { v.playbackRate = desiredSpeed; } catch (e) {}
      }
    }
    if (preferPlayer && mp && typeof mp.playVideo === 'function') {
      try { mp.playVideo(); } catch (e) {}
    }
    if (!v) return;
    try {
      if (!isAdPlaying()) {
        v.muted = false;
        v.volume = desiredVolume;
      }
      var p = v.play();
      if (p && typeof p.catch === 'function') {
        p.catch(function() {
          if (userPaused) return;
          try {
            v.muted = true;
            var p2 = v.play();
            if (p2 && typeof p2.then === 'function') {
              p2.then(function() {
                setTimeout(function() {
                  if (!isAdPlaying()) { v.muted = false; v.volume = desiredVolume; }
                }, 140);
              }).catch(function() {});
            }
          } catch (e1) {}
        });
      }
    } catch (e) {}
  }

  function skipAnyAd() {
    var adNow = isAdPlaying();
    var v = getVideo();
    if (!adNow) {
      if (wasAdPlaying && v) {
        wasAdPlaying = false;
        v.muted = false;
        v.volume = desiredVolume;
        try { v.playbackRate = desiredSpeed; } catch (e) {}
        if (!userPaused && v.paused && !v.ended) safePlay(v, getPlayer(), false);
      }
      return false;
    }
    wasAdPlaying = true;
    if (v) {
      v.muted = true;
      // Only jump currentTime to v.duration on a separate ad stream (prevents skipping an entire song if SSAI-stitched!)
      var liveVid = livePlayerVideoId();
      var isSeparateAdStream = !targetVideoId || !liveVid || liveVid !== targetVideoId || v.duration <= 90;
      if (isSeparateAdStream && isFinite(v.duration) && v.duration > 0 && v.duration < 300 && v.currentTime < v.duration - 0.15) {
        try { v.currentTime = v.duration; } catch (e) {}
      }
      try { v.playbackRate = 16; } catch (e) {}
    }
    var btns = document.querySelectorAll(AD_SKIP_SELECTORS);
    for (var i = 0; i < btns.length; i++) {
      var r = btns[i].getBoundingClientRect();
      if (r && r.width > 10 && r.height > 10) {
        try { btns[i].click(); } catch (e) {}
      }
    }
    return true;
  }

  function canEmitEndedFor(vid) {
    if (!vid || endedSentForId === vid) return false;
    if (targetVideoId && vid !== targetVideoId) return false;
    if (isAdPlaying()) return false;
    if (!hasProgressedForTarget && (Date.now() - loadStartedAt) < 4500) return false;
    return true;
  }

  function emitEnded(vid) {
    if (!canEmitEndedFor(vid)) return false;
    endedSentForId = vid;
    post({ type: 'ended', videoId: vid });
    return true;
  }

  function bindVideoGuards(v) {
    if (!v || v.__kongBound) return;
    v.__kongBound = true;
    v.setAttribute('playsinline', '');
    v.playsInline = true;

    v.addEventListener('pause', function() {
      if (!userPaused && Date.now() < startupGuardUntil && !v.ended && !isAdPlaying()) {
        setTimeout(function() { if (!userPaused && v.paused && !v.ended) safePlay(v, getPlayer(), false); }, 150);
        setTimeout(function() { if (!userPaused && v.paused && !v.ended) safePlay(v, getPlayer(), true); }, 500);
      }
    });

    v.addEventListener('ended', function() {
      if (isAdPlaying()) return;
      emitEnded(currentUrlVideoId());
    });
  }

  function triggerSpaAnchor(videoId) {
    try {
      var app = document.querySelector('ytm-app') || document.body;
      if (app) {
        var a = document.createElement('a');
        a.href = '/watch?v=' + videoId;
        a.style.display = 'none';
        app.appendChild(a);
        a.click();
        setTimeout(function() { try { a.remove(); } catch (e) {} }, 120);
        return true;
      }
    } catch (e) {}
    return false;
  }

  function kickstart(speed, expectedVid) {
    if (speed) desiredSpeed = speed;
    if (expectedVid) targetVideoId = expectedVid;
    userPaused = false;
    startupGuardUntil = Date.now() + 4500;
    injectCleanCSS();
    if (kickstartTimer) clearInterval(kickstartTimer);
    var attempts = 0;
    var spaFallbackTried = false;
    kickstartTimer = setInterval(function() {
      attempts++;
      injectCleanCSS();
      if (skipAnyAd()) return;
      var v = getVideo();
      var mp = getPlayer();
      disableAutonav(mp);
      if (v) {
        bindVideoGuards(v);
        var unmute = document.querySelector('.ytp-unmute, .ytp-unmute-inner');
        if (unmute) { try { unmute.click(); } catch (e) {} }
        var liveVid = livePlayerVideoId();
        var vidMatches = !expectedVid || !liveVid || liveVid === expectedVid;
        var pState = getPlayerState(mp);

        if (expectedVid && liveVid && liveVid !== expectedVid && attempts >= 5 && !spaFallbackTried) {
          spaFallbackTried = true;
          triggerSpaAnchor(expectedVid);
          return;
        }
        if (vidMatches && pState !== 3 && v.paused && !userPaused) {
          safePlay(v, mp, attempts % 2 === 1);
        }
        if (!v.paused && !v.ended && v.readyState >= 2 && vidMatches && v.currentTime > 0.1) {
          hasProgressedForTarget = true;
          clearInterval(kickstartTimer);
          kickstartTimer = null;
        }
      }
      if (attempts > 32) {
        clearInterval(kickstartTimer);
        kickstartTimer = null;
      }
    }, 350);
  }

  window.__kongLoadVideo = function(videoId, speed) {
    targetVideoId = videoId || '';
    endedSentForId = '';
    hasProgressedForTarget = false;
    loadStartedAt = Date.now();
    startupGuardUntil = Date.now() + 4500;
    userPaused = false;
    if (speed) desiredSpeed = speed;
    try {
      var mp = getPlayer();
      disableAutonav(mp);
      if (mp && typeof mp.loadVideoById === 'function') {
        mp.loadVideoById({ videoId: videoId, startSeconds: 0 });
        setTimeout(function() {
          if (targetVideoId === videoId && !userPaused) kickstart(desiredSpeed, videoId);
        }, 250);
        return true;
      }
    } catch (e) {}
    if (triggerSpaAnchor(videoId)) {
      kickstart(desiredSpeed, videoId);
      return true;
    }
    return false;
  };

  window.__kongVerifyOrNavigate = function(videoId, speed) {
    if (userPaused || (videoId && targetVideoId && targetVideoId !== videoId)) return;
    if (speed) desiredSpeed = speed;
    var liveVid = livePlayerVideoId();
    var v = getVideo();
    var mp = getPlayer();
    if (videoId && liveVid && liveVid !== videoId) {
      triggerSpaAnchor(videoId);
      kickstart(desiredSpeed, videoId);
      return;
    }
    if (v && (v.paused || v.ended)) {
      if (mp && typeof mp.loadVideoById === 'function' && v.ended) {
        try { mp.loadVideoById({ videoId: videoId, startSeconds: 0 }); } catch (e) {}
      }
      safePlay(v, mp, true);
      kickstart(desiredSpeed, videoId);
    }
  };

  window.__kongForcePlay = function(speed) {
    if (userPaused) return;
    if (speed) desiredSpeed = speed;
    startupGuardUntil = Date.now() + 3500;
    safePlay(getVideo(), getPlayer(), true);
  };

  window.__kongKickstart = function(speed, expectedVid) {
    endedSentForId = '';
    hasProgressedForTarget = false;
    loadStartedAt = Date.now();
    kickstart(speed, expectedVid);
  };

  window.__kongResetEnded = function() {
    endedSentForId = '';
    hasProgressedForTarget = false;
    loadStartedAt = Date.now();
    startupGuardUntil = Date.now() + 3000;
  };

  window.__kongCmd = function(cmd, speed) {
    if (speed) desiredSpeed = speed;
    var v = getVideo();
    var mp = getPlayer();
    if (cmd === 'play') {
      userPaused = false;
      startupGuardUntil = Date.now() + 2500;
      if (v && !v.paused && !v.ended) return;
      safePlay(v, mp, !v);
    } else if (cmd === 'pause') {
      userPaused = true;
      if (v && !v.paused) { try { v.pause(); } catch (e) {} }
      if (mp && typeof mp.pauseVideo === 'function') { try { mp.pauseVideo(); } catch (e) {} }
    }
  };

  window.__kongSeek = function(sec) {
    var v = getVideo();
    var mp = getPlayer();
    if (sec <= 1.0) endedSentForId = '';
    if (mp && typeof mp.seekTo === 'function') { try { mp.seekTo(sec, true); } catch (e) {} }
    if (v && isFinite(sec)) { try { v.currentTime = sec; } catch (e) {} }
  };

  window.__kongSetSpeed = function(speed) {
    desiredSpeed = speed || 1.0;
    var v = getVideo();
    var mp = getPlayer();
    if (mp && typeof mp.setPlaybackRate === 'function') { try { mp.setPlaybackRate(desiredSpeed); } catch (e) {} }
    if (v && !isAdPlaying()) { try { v.playbackRate = desiredSpeed; } catch (e) {} }
  };

  window.__kongSetVolume = function(vol) {
    desiredVolume = Math.max(0.05, Math.min(1.0, vol));
    var v = getVideo();
    if (v && !isAdPlaying()) { try { v.volume = desiredVolume; } catch (e) {} }
  };

  window.__kongSnapshot = function() {
    var v = getVideo();
    var mp = getPlayer();
    var cur = (v && isFinite(v.currentTime) && v.currentTime >= 0) ? v.currentTime : 0;
    var dur = (v && isFinite(v.duration) && v.duration > 0) ? v.duration : 0;
    if (dur <= 0 && mp && typeof mp.getDuration === 'function') {
      try { var md = mp.getDuration(); if (isFinite(md) && md > 0) dur = md; } catch (e) {}
    }
    return {
      playing: !!(v && !v.paused && !v.ended && v.readyState >= 2),
      ended: !!(v && v.ended),
      playerState: getPlayerState(mp),
      currentTime: cur,
      duration: dur,
      videoId: currentUrlVideoId()
    };
  };

  setInterval(function() {
    injectCleanCSS();
    if (skipAnyAd()) return;
    var v = getVideo();
    if (!v) return;
    bindVideoGuards(v);
    var mp = getPlayer();
    disableAutonav(mp);
    var pState = getPlayerState(mp);

    var cur = (isFinite(v.currentTime) && v.currentTime >= 0) ? v.currentTime : 0;
    if (cur <= 0 && mp && typeof mp.getCurrentTime === 'function') {
      try { var mc = mp.getCurrentTime(); if (isFinite(mc) && mc >= 0) cur = mc; } catch (e) {}
    }
    var dur = (isFinite(v.duration) && v.duration > 0) ? v.duration : 0;
    if (dur <= 0 && mp && typeof mp.getDuration === 'function') {
      try { var md = mp.getDuration(); if (isFinite(md) && md > 0) dur = md; } catch (e) {}
    }
    var playing = !v.paused && !v.ended && v.readyState >= 2;
    var vid = currentUrlVideoId();

    if ((!targetVideoId || vid === targetVideoId) && !v.ended && dur > 3) {
      if ((cur > 0.2 && cur < dur - 1.5) || (playing && cur < dur - 1.0)) {
        hasProgressedForTarget = true;
      }
    }

    var nearEnd = (dur > 5 && cur >= dur - 0.65);
    var earlyStop = (dur > 5 && cur >= dur - 1.8 && v.paused && !userPaused && hasProgressedForTarget);
    if ((v.ended || pState === 0 || nearEnd || earlyStop) && canEmitEndedFor(vid)) {
      emitEnded(vid);
      return;
    }

    var rawTitle = '';
    try {
      if (mp && typeof mp.getVideoData === 'function') {
        var vd = mp.getVideoData();
        if (vd && vd.title) rawTitle = String(vd.title).trim();
      }
    } catch (e) {}
    if (!rawTitle) {
      rawTitle = (document.title || '').replace(/\s*-\s*YouTube$/i, '').trim();
    }
    post({
      type: 'state',
      playing: playing,
      currentTime: cur,
      duration: dur,
      videoId: vid,
      title: rawTitle
    });
  }, 450);
})();
"""
}
