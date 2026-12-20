import Foundation
import SwiftUI
import UIKit
import WebKit

@MainActor
final class YouTubeWebEngine: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    struct PlaybackSnapshot {
        let playing: Bool
        let ended: Bool
        let playerState: Int
        let currentTime: Double
        let duration: Double
        let videoId: String
    }

    let webView: WKWebView

    var onStateUpdate: ((Bool, Double, Double, String, String) -> Void)?
    var onTrackEnded: ((String) -> Void)?
    var onRemoteCommand: ((String) -> Void)?
    var onLoadError: ((String) -> Void)?

    private var hasLoadedYouTubeOrigin = false
    private var activeVideoId: String = ""
    private var desiredSpeed: Double = 1.0
    private var activeTrackConfirmedPlaying = false
    private var userPausedEngine = false
    private var loadFallbackTask: Task<Void, Never>?
    private var weakHandler: WeakScriptHandler?

    private static let mobileSafariUA =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 18_3 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Mobile/15E148 Safari/604.1"

    override init() {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.allowsAirPlayForMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.websiteDataStore = .default()

        let ucc = WKUserContentController()
        let script = WKUserScript(
            source: Self.injectedJavaScript,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        )
        ucc.addUserScript(script)
        config.userContentController = ucc

        let wv = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 220), configuration: config)
        wv.customUserAgent = Self.mobileSafariUA
        wv.isOpaque = false
        wv.backgroundColor = .black
        wv.scrollView.backgroundColor = .black
        wv.scrollView.isScrollEnabled = false
        wv.scrollView.bounces = false
        wv.scrollView.contentInsetAdjustmentBehavior = .never
        self.webView = wv

        super.init()

        let proxy = WeakScriptHandler(target: self)
        self.weakHandler = proxy
        ucc.add(proxy, name: "kongBridge")
        wv.navigationDelegate = self
        wv.uiDelegate = self

        installContentBlocker()
    }

    // MARK: - Playback Commands

    func loadVideo(videoId: String, speed: Double) {
        activeVideoId = videoId
        desiredSpeed = speed
        activeTrackConfirmedPlaying = false
        userPausedEngine = false
        let escapedId = videoId.replacingOccurrences(of: "'", with: "")

        scheduleLoadFallbackWatchdog(videoId: escapedId, speed: speed)

        let isOnYouTube = (webView.url?.host?.lowercased().contains("youtube.com") == true)
        if hasLoadedYouTubeOrigin && isOnYouTube {
            // In-place SPA load inside the ALREADY-LOADED WKWebView!
            // Zero full-page reload -> works seamlessly even while the iPhone screen is LOCKED!
            let js = "window.__kongLoadVideo && window.__kongLoadVideo('\(escapedId)', \(speed));"
            webView.evaluateJavaScript(js) { [weak self] result, error in
                Task { @MainActor in
                    guard let self, self.activeVideoId == escapedId else { return }
                    let handled = (result as? Bool) == true
                    if error != nil || !handled {
                        self.loadWatchPageDirectly(videoId: escapedId)
                    }
                }
            }
        } else {
            loadWatchPageDirectly(videoId: escapedId)
        }
    }

    /// Guarantees track switches NEVER stall silently if `m.youtube.com`'s `loadVideoById`
    /// fails, gets cued/paused, or hits CarPlay autoplay gates.
    private func scheduleLoadFallbackWatchdog(videoId: String, speed: Double) {
        loadFallbackTask?.cancel()
        loadFallbackTask = Task { @MainActor [weak self] in
            // Stage 1 (3.2s): verify SPA switch actually loaded `videoId`; if not, trigger ytm-app SPA navigation
            try? await Task.sleep(nanoseconds: 3_200_000_000)
            guard let self, !Task.isCancelled,
                  self.activeVideoId == videoId,
                  !self.activeTrackConfirmedPlaying,
                  !self.userPausedEngine else { return }
            let jsVerify = "window.__kongVerifyOrNavigate && window.__kongVerifyOrNavigate('\(videoId)', \(speed));"
            self.webView.evaluateJavaScript(jsVerify, completionHandler: nil)

            // Stage 2 (6.8s total): if still not playing, do a clean direct watch page load
            try? await Task.sleep(nanoseconds: 3_600_000_000)
            guard !Task.isCancelled,
                  self.activeVideoId == videoId,
                  !self.activeTrackConfirmedPlaying,
                  !self.userPausedEngine else { return }
            self.loadWatchPageDirectly(videoId: videoId)

            // Stage 3 (11.5s total): if loaded but CarPlay/WebKit paused autoplay, force muted->unmuted kick
            try? await Task.sleep(nanoseconds: 4_700_000_000)
            guard !Task.isCancelled,
                  self.activeVideoId == videoId,
                  !self.activeTrackConfirmedPlaying,
                  !self.userPausedEngine else { return }
            let jsForce = "window.__kongForcePlay && window.__kongForcePlay(\(speed));"
            self.webView.evaluateJavaScript(jsForce, completionHandler: nil)
        }
    }

    private func loadWatchPageDirectly(videoId: String) {
        guard let url = URL(string: "https://m.youtube.com/watch?v=\(videoId)") else { return }
        var req = URLRequest(url: url)
        req.setValue("https://m.youtube.com/", forHTTPHeaderField: "Referer")
        webView.load(req)
    }

    func play() {
        userPausedEngine = false
        webView.evaluateJavaScript("window.__kongCmd && window.__kongCmd('play', \(desiredSpeed));", completionHandler: nil)
    }

    func pause() {
        userPausedEngine = true
        loadFallbackTask?.cancel()
        webView.evaluateJavaScript("window.__kongCmd && window.__kongCmd('pause', \(desiredSpeed));", completionHandler: nil)
    }

    func seek(to seconds: Double) {
        guard seconds.isFinite && seconds >= 0 else { return }
        webView.evaluateJavaScript("window.__kongSeek && window.__kongSeek(\(seconds));", completionHandler: nil)
    }

    func resetEndedState() {
        webView.evaluateJavaScript("window.__kongResetEnded && window.__kongResetEnded();", completionHandler: nil)
    }

    func setPlaybackSpeed(_ speed: Double) {
        desiredSpeed = speed
        webView.evaluateJavaScript("window.__kongSetSpeed && window.__kongSetSpeed(\(speed));", completionHandler: nil)
    }

    func updateMediaMetadata(title: String, artist: String, artworkUrl: String) {
        let safeTitle = Self.jsEscape(title)
        let safeArtist = Self.jsEscape(artist)
        let safeArt = Self.jsEscape(artworkUrl)
        let js = "window.__kongSetMetadata && window.__kongSetMetadata('\(safeTitle)', '\(safeArtist)', '\(safeArt)');"
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    private static func jsEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
    }

    func notifyAppBackground(_ isBackground: Bool) {
        webView.evaluateJavaScript("window.__kongSetBackground && window.__kongSetBackground(\(isBackground ? "true" : "false"));", completionHandler: nil)
    }

    func notifyAudioRouteChanged(isCarPlay: Bool) {
        let flag = isCarPlay ? "true" : "false"
        webView.evaluateJavaScript("window.__kongOnRouteChanged && window.__kongOnRouteChanged(\(flag), \(desiredSpeed));", completionHandler: nil)
    }

    func queryPlaybackSnapshot() async -> PlaybackSnapshot? {
        await withCheckedContinuation { continuation in
            let js = "window.__kongSnapshot ? window.__kongSnapshot() : null;"
            webView.evaluateJavaScript(js) { result, _ in
                guard let dict = result as? [String: Any] else {
                    continuation.resume(returning: nil)
                    return
                }
                let snap = PlaybackSnapshot(
                    playing: (dict["playing"] as? NSNumber)?.boolValue ?? false,
                    ended: (dict["ended"] as? NSNumber)?.boolValue ?? false,
                    playerState: (dict["playerState"] as? NSNumber)?.intValue ?? -1,
                    currentTime: (dict["currentTime"] as? NSNumber)?.doubleValue ?? 0,
                    duration: (dict["duration"] as? NSNumber)?.doubleValue ?? 0,
                    videoId: (dict["videoId"] as? String) ?? ""
                )
                continuation.resume(returning: snap)
            }
        }
    }

    func clearCache() {
        let types: Set<String> = [
            WKWebsiteDataTypeDiskCache,
            WKWebsiteDataTypeMemoryCache,
            WKWebsiteDataTypeOfflineWebApplicationCache
        ]
        WKWebsiteDataStore.default().removeData(ofTypes: types, modifiedSince: .distantPast) {}
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if webView.url?.host?.lowercased().contains("youtube.com") == true {
            hasLoadedYouTubeOrigin = true
            let escapedId = activeVideoId.replacingOccurrences(of: "'", with: "")
            webView.evaluateJavaScript("window.__kongKickstart && window.__kongKickstart(\(desiredSpeed), '\(escapedId)');", completionHandler: nil)
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        let ns = error as NSError
        if ns.code == NSURLErrorCancelled { return }
        onLoadError?(error.localizedDescription)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let ns = error as NSError
        if ns.code == NSURLErrorCancelled { return }
        onLoadError?(error.localizedDescription)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        hasLoadedYouTubeOrigin = false
        activeTrackConfirmedPlaying = false
        if !activeVideoId.isEmpty {
            loadWatchPageDirectly(videoId: activeVideoId)
        }
    }

    // Handle target="_blank" links safely without breaking playback
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        return nil
    }

    // MARK: - Message Handling

    fileprivate func handleScriptMessage(_ body: Any) {
        guard let dict = body as? [String: Any],
              let type = dict["type"] as? String else { return }

        switch type {
        case "state":
            let playing = (dict["playing"] as? Bool) ?? false
            let cur = (dict["currentTime"] as? Double) ?? 0
            let dur = (dict["duration"] as? Double) ?? 0
            let vid = (dict["videoId"] as? String) ?? ""
            let title = (dict["title"] as? String) ?? ""
            if playing && (vid.isEmpty || vid == activeVideoId) && cur > 0.05 {
                activeTrackConfirmedPlaying = true
                loadFallbackTask?.cancel()
            }
            onStateUpdate?(playing, cur, dur, vid, title)
        case "ended":
            let vid = (dict["videoId"] as? String) ?? activeVideoId
            onTrackEnded?(vid)
        case "remote":
            if let cmd = dict["cmd"] as? String {
                if cmd == "paused_sync" || cmd == "pause" {
                    userPausedEngine = true
                    loadFallbackTask?.cancel()
                } else if cmd == "playing_sync" || cmd == "play" {
                    userPausedEngine = false
                }
                onRemoteCommand?(cmd)
            }
        default:
            break
        }
    }

    // MARK: - Native WebKit Network Ad Blocker (Strict WebKit Regex Subset)

    private func installContentBlocker() {
        // Strict WebKit Content Blocker JSON rules: NO |, {}, (?:, \d, \w, \s, \b
        // NOTE: Never block jnn-pa.googleapis.com (PO-Token) or googlevideo.com!
        // /get_midroll_info & /youtubei/v1/ad_break are stubbed to 200 {} in JS (0ms, zero retry stall).
        let rules: [[String: Any]] = [
            ["trigger": ["url-filter": "^https?://.*doubleclick\\.net/"], "action": ["type": "block"]],
            ["trigger": ["url-filter": "^https?://.*googlesyndication\\.com/"], "action": ["type": "block"]],
            ["trigger": ["url-filter": "^https?://.*googleadservices\\.com/"], "action": ["type": "block"]],
            ["trigger": ["url-filter": "^https?://.*adservice\\.google\\."], "action": ["type": "block"]],
            ["trigger": ["url-filter": "^https?://.*s0\\.2mdn\\.net/"], "action": ["type": "block"]],
            ["trigger": ["url-filter": "^https?://.*google-analytics\\.com/"], "action": ["type": "block"]],
            ["trigger": ["url-filter": "^https?://.*imasdk\\.googleapis\\.com/"], "action": ["type": "block"]],
            ["trigger": ["url-filter": "^https?://.*youtube\\.com/pagead/"], "action": ["type": "block"]],
            ["trigger": ["url-filter": "^https?://.*youtube\\.com/pcs/activeview"], "action": ["type": "block"]],
            ["trigger": ["url-filter": "^https?://.*youtube\\.com/api/stats/ads"], "action": ["type": "block"]],
            ["trigger": ["url-filter": "^https?://.*youtube\\.com/ptracking"], "action": ["type": "block"]],
            ["trigger": ["url-filter": "^https?://.*youtube\\.com/youtubei/v1/log_event"], "action": ["type": "block"]]
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: rules),
              let jsonStr = String(data: data, encoding: .utf8) else { return }

        WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "kong_tube_v3_adblock",
            encodedContentRuleList: jsonStr
        ) { [weak self] ruleList, _ in
            guard let self, let ruleList else { return }
            Task { @MainActor in
                self.webView.configuration.userContentController.add(ruleList)
            }
        }
    }

    // MARK: - Injected JavaScript (Ad Pruner + Ad Auto-Skip + Reliable SPA Auto-Next + CarPlay Guard)

    private static let injectedJavaScript = #"""
(function() {
  if (window.__kongV3Installed) return;
  window.__kongV3Installed = true;

  var userPaused = false;
  var isBackground = false;
  var bgEnteredAt = 0;
  var desiredSpeed = 1.0;
  var targetVideoId = '';
  var endedSentForId = '';
  var loadStartedAt = 0;
  var startupGuardUntil = 0;
  var routeGuardUntil = 0;
  var hasProgressedForTarget = false;
  var lastPosStateAt = 0;
  var kickstartTimer = null;
  var wasAdPlaying = false;
  var mediaSessionWired = false;

  function post(payload) {
    try {
      if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.kongBridge) {
        window.webkit.messageHandlers.kongBridge.postMessage(payload);
      }
    } catch (e) {}
  }

  // 1. W3C Audio Session + Visibility Spoofing
  try {
    if (navigator.audioSession) {
      navigator.audioSession.type = 'playback';
    }
  } catch (e) {}
  try {
    Object.defineProperty(document, 'hidden', { get: function() { return false; }, configurable: true });
    Object.defineProperty(document, 'webkitHidden', { get: function() { return false; }, configurable: true });
    Object.defineProperty(document, 'visibilityState', { get: function() { return 'visible'; }, configurable: true });
    var blockVis = function(e) { e.stopImmediatePropagation(); };
    document.addEventListener('visibilitychange', blockVis, true);
    document.addEventListener('webkitvisibilitychange', blockVis, true);
    window.addEventListener('pagehide', blockVis, true);
  } catch (e) {}

  // 2. Deep Recursive JSON Ad & Anti-AdBlock Pruner + ytInitialPlayerResponse Trap + Fetch/XHR Interceptors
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
      // Recurse ONLY into known SPA/watch nested containers (never walks huge unrelated trees)
      var nested = ['playerResponse', 'response', 'auxiliaryUi', 'messageRenderers'];
      for (var n = 0; n < nested.length; n++) {
        var child = obj[nested[n]];
        if (child && typeof child === 'object') {
          stripAdsDeep(child, depth + 1);
        }
      }
    } catch (e) {}
    return obj;
  }

  // Trap initial HTML inline ytInitialPlayerResponse BEFORE YouTube's player reads it!
  // (Deliberately do NOT trap ytInitialData so m.youtube.com SPA router state stays 100% untouched.)
  try {
    var _storedPlayerResp = window.ytInitialPlayerResponse;
    if (_storedPlayerResp && typeof _storedPlayerResp === 'object') {
      stripAdsDeep(_storedPlayerResp, 0);
    }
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

  function isPlayerOrNextUrl(url) {
    return !!(url && (url.indexOf('/youtubei/v1/player') !== -1 || url.indexOf('/youtubei/v1/next') !== -1));
  }

  try {
    var origFetch = window.fetch;
    if (origFetch) {
      window.fetch = function(input, init) {
        var url = (typeof input === 'string') ? input : (input && input.url ? input.url : '');
        // Stub mid-roll ad break requests to instant 200 {} (0ms, zero player retry stall!)
        if (isMidrollBreakUrl(url)) {
          return Promise.resolve(new Response('{}', {
            status: 200,
            statusText: 'OK',
            headers: { 'Content-Type': 'application/json' }
          }));
        }
        var p = origFetch.apply(this, arguments);
        if (isPlayerOrNextUrl(url)) {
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

  // Also intercept XMLHttpRequest for mid-roll ad_break & player/next fallback paths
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

  // 3. Clean Player Stage CSS (hide web chrome, Pause Ads, Shoppable/QR overlays, Anti-AdBlock popups, comments)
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

  function disableYouTubeAutonav(mp) {
    try {
      if (mp && typeof mp.setAutonav === 'function') {
        mp.setAutonav(false);
      }
    } catch (e) {}
  }

  function livePlayerVideoId() {
    try {
      var mp = getPlayer();
      if (mp && typeof mp.getVideoData === 'function') {
        var vd = mp.getVideoData();
        if (vd && vd.video_id && vd.video_id.length === 11) {
          return vd.video_id;
        }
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
    // CRITICAL: Only trust #movie_player's live ad-showing/ad-interrupting class OR a genuinely visible skip button!
    // Never trust standalone ad-badge/overlay divs which can linger briefly on normal songs.
    var mp = getPlayer();
    if (mp && (mp.classList.contains('ad-showing') || mp.classList.contains('ad-interrupting'))) {
      return true;
    }
    var skipBtn = document.querySelector(AD_SKIP_SELECTORS);
    if (skipBtn) {
      var rect = skipBtn.getBoundingClientRect();
      if (rect && rect.width > 10 && rect.height > 10) {
        return true;
      }
    }
    return false;
  }

  function dismissConsentAndUnmute() {
    var unmute = document.querySelector('.ytp-unmute, .ytp-unmute-inner, button[aria-label*="Unmute"], button[aria-label*="เปิดเสียง"]');
    if (unmute) { try { unmute.click(); } catch (e) {} }
    var v = getVideo();
    if (v && v.muted && !isAdPlaying()) {
      v.muted = false;
      v.volume = 1.0;
    }
  }

  // Promise-safe playback starter with CarPlay / iOS WebKit autoplay recovery
  function safePlay(v, mp, preferPlayer) {
    if (userPaused) return;
    if (!v) v = getVideo();
    if (!mp) mp = getPlayer();
    if (v) {
      v.setAttribute('playsinline', '');
      v.setAttribute('webkit-playsinline', '');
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
        v.volume = 1.0;
      }
      var playPromise = v.play();
      if (playPromise && typeof playPromise.catch === 'function') {
        playPromise.catch(function() {
          if (userPaused) return;
          // CarPlay / iOS WebKit route-switch gate fallback: brief muted play -> immediate unmute
          try {
            v.muted = true;
            var p2 = v.play();
            if (p2 && typeof p2.then === 'function') {
              p2.then(function() {
                setTimeout(function() {
                  if (!isAdPlaying()) {
                    v.muted = false;
                    v.volume = 1.0;
                  }
                }, 140);
              }).catch(function() {
                if (mp && typeof mp.playVideo === 'function') {
                  try { mp.playVideo(); } catch (e2) {}
                }
              });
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
        try { v.playbackRate = desiredSpeed; } catch (e) {}
        if (!userPaused && v.paused && !v.ended) {
          safePlay(v, getPlayer(), false);
        }
      }
      return false;
    }
    wasAdPlaying = true;
    if (v) {
      v.muted = true;
      // Only jump currentTime to v.duration when playing a separate ad stream (NOT an SSAI ad stitched into the main song!).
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
    // CRITICAL: Prevent stale end-of-track values from previous video from triggering an instant
    // cascade skip while the new video is still loading!
    var elapsedSinceLoad = Date.now() - loadStartedAt;
    if (!hasProgressedForTarget && elapsedSinceLoad < 4500) {
      return false;
    }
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
    v.setAttribute('webkit-playsinline', '');
    v.playsInline = true;

    v.addEventListener('playing', function() {
      wireMediaSession();
      applyKongMediaHandlers();
      try { if ('mediaSession' in navigator) navigator.mediaSession.playbackState = 'playing'; } catch (e) {}
    });

    v.addEventListener('pause', function() {
      var now = Date.now();
      var inLockTransition = isBackground && (now - bgEnteredAt) < 2500;
      var inRouteTransition = now < routeGuardUntil;
      var inStartupWindow = now < startupGuardUntil;
      if (!userPaused && (inLockTransition || inRouteTransition || inStartupWindow) && !v.ended && !isAdPlaying()) {
        setTimeout(function() { if (!userPaused && v.paused && !v.ended) { safePlay(v, getPlayer(), false); } }, 120);
        setTimeout(function() { if (!userPaused && v.paused && !v.ended) { safePlay(v, getPlayer(), true); } }, 420);
        setTimeout(function() { if (!userPaused && v.paused && !v.ended) { safePlay(v, getPlayer(), false); } }, 900);
      } else if (userPaused) {
        try { if ('mediaSession' in navigator) navigator.mediaSession.playbackState = 'paused'; } catch (e) {}
      }
    });

    v.addEventListener('ended', function() {
      if (isAdPlaying()) return;
      var vid = currentUrlVideoId();
      emitEnded(vid);
    });
  }

  // Ensure playsinline is enforced the instant YouTube creates any <video> element (important for CarPlay!)
  try {
    var obs = new MutationObserver(function() {
      var v = getVideo();
      if (v && !v.__kongBound) {
        bindVideoGuards(v);
      }
    });
    obs.observe(document.documentElement || document, { childList: true, subtree: true });
  } catch (e) {}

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
      disableYouTubeAutonav(mp);
      if (v) {
        bindVideoGuards(v);
        dismissConsentAndUnmute();
        if (Math.abs(v.playbackRate - desiredSpeed) > 0.02) {
          try { v.playbackRate = desiredSpeed; } catch (e) {}
        }
        var liveVid = livePlayerVideoId();
        var vidMatches = !expectedVid || !liveVid || liveVid === expectedVid;
        var pState = getPlayerState(mp);

        // If loadVideoById didn't switch the video after ~1.75s, trigger m.youtube.com SPA anchor router
        if (expectedVid && liveVid && liveVid !== expectedVid && attempts >= 5 && !spaFallbackTried) {
          spaFallbackTried = true;
          triggerSpaAnchor(expectedVid);
          return;
        }

        // Wait while player is switching to expectedVid or actively buffering (state 3)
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

  // 4. In-Place SPA Track Loader (Zero Page Reload -> Works While Screen Is Locked & On CarPlay!)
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
      disableYouTubeAutonav(mp);
      if (mp && typeof mp.loadVideoById === 'function') {
        // Object syntax with startSeconds: 0 is more reliable than bare string on m.youtube.com
        mp.loadVideoById({ videoId: videoId, startSeconds: 0 });
        setTimeout(function() {
          if (targetVideoId === videoId && !userPaused) {
            kickstart(desiredSpeed, videoId);
          }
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
      // loadVideoById silently stalled on previous track -> force SPA router navigation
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
    var v = getVideo();
    var mp = getPlayer();
    safePlay(v, mp, true);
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

  window.__kongOnRouteChanged = function(isCarPlay, speed) {
    if (speed) desiredSpeed = speed;
    routeGuardUntil = Date.now() + 4000;
    if (userPaused) return;
    var v = getVideo();
    var mp = getPlayer();
    if (!v) return;
    var retry = function(prefer) {
      if (userPaused) return;
      var vidEl = getVideo();
      if (vidEl && vidEl.paused && !vidEl.ended && !isAdPlaying()) {
        safePlay(vidEl, getPlayer(), prefer);
      }
    };
    retry(true);
    setTimeout(function() { retry(false); }, 350);
    setTimeout(function() { retry(true); }, 950);
    if (isCarPlay) {
      setTimeout(function() { retry(false); }, 1800);
    }
  };

  window.__kongSnapshot = function() {
    var v = getVideo();
    var mp = getPlayer();
    var cur = (v && isFinite(v.currentTime) && v.currentTime >= 0) ? v.currentTime : 0;
    var dur = (v && isFinite(v.duration) && v.duration > 0) ? v.duration : 0;
    if (dur <= 0 && mp && typeof mp.getDuration === 'function') {
      try {
        var md = mp.getDuration();
        if (isFinite(md) && md > 0) dur = md;
      } catch (e) {}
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

  window.__kongCmd = function(cmd, speed) {
    if (speed) desiredSpeed = speed;
    var v = getVideo();
    var mp = getPlayer();
    if (cmd === 'play') {
      userPaused = false;
      startupGuardUntil = Date.now() + 2500;
      dismissConsentAndUnmute();
      if (v && !v.paused && !v.ended) {
        try { if ('mediaSession' in navigator) navigator.mediaSession.playbackState = 'playing'; } catch (e) {}
        return;
      }
      safePlay(v, mp, !v);
      try { if ('mediaSession' in navigator) navigator.mediaSession.playbackState = 'playing'; } catch (e) {}
    } else if (cmd === 'pause') {
      userPaused = true;
      if (v && !v.paused) { try { v.pause(); } catch (e) {} }
      if (mp && typeof mp.pauseVideo === 'function') { try { mp.pauseVideo(); } catch (e) {} }
      try { if ('mediaSession' in navigator) navigator.mediaSession.playbackState = 'paused'; } catch (e) {}
    }
  };

  window.__kongSeek = function(sec) {
    var v = getVideo();
    var mp = getPlayer();
    if (sec <= 1.0) {
      endedSentForId = '';
    }
    if (mp && typeof mp.seekTo === 'function') {
      try { mp.seekTo(sec, true); } catch (e) {}
    }
    if (v && isFinite(sec)) {
      try { v.currentTime = sec; } catch (e) {}
    }
  };

  window.__kongSetSpeed = function(speed) {
    desiredSpeed = speed || 1.0;
    var v = getVideo();
    var mp = getPlayer();
    if (mp && typeof mp.setPlaybackRate === 'function') {
      try { mp.setPlaybackRate(desiredSpeed); } catch (e) {}
    }
    if (v && !isAdPlaying()) {
      try { v.playbackRate = desiredSpeed; } catch (e) {}
    }
  };

  window.__kongSetBackground = function(bg) {
    isBackground = !!bg;
    if (isBackground) {
      bgEnteredAt = Date.now();
      if (!userPaused) {
        var v = getVideo();
        if (v && v.paused && !v.ended) {
          safePlay(v, getPlayer(), false);
        }
      }
    }
  };

  // 5. Lock navigator.mediaSession so Lock Screen, Control Center & CarPlay ALWAYS show Prev/Next Track
  //    AND execute play/pause SYNCHRONOUSLY inside WebKit's blessed remote-command handler!
  var origSetActionHandler = null;
  function applyKongMediaHandlers() {
    if (!origSetActionHandler) return;
    try {
      origSetActionHandler('play', function() {
        userPaused = false;
        startupGuardUntil = Date.now() + 2500;
        dismissConsentAndUnmute();
        safePlay(getVideo(), getPlayer(), true);
        try { navigator.mediaSession.playbackState = 'playing'; } catch (e) {}
        post({ type: 'remote', cmd: 'playing_sync' });
      });
      origSetActionHandler('pause', function() {
        userPaused = true;
        var mp = getPlayer();
        var v = getVideo();
        if (mp && typeof mp.pauseVideo === 'function') { try { mp.pauseVideo(); } catch (e) {} }
        if (v) { try { v.pause(); } catch (e) {} }
        try { navigator.mediaSession.playbackState = 'paused'; } catch (e) {}
        post({ type: 'remote', cmd: 'paused_sync' });
      });
      origSetActionHandler('nexttrack', function() {
        userPaused = false;
        post({ type: 'remote', cmd: 'next' });
      });
      origSetActionHandler('previoustrack', function() {
        userPaused = false;
        post({ type: 'remote', cmd: 'prev' });
      });
      origSetActionHandler('seekto', function(details) {
        if (details && isFinite(details.seekTime)) {
          window.__kongSeek(details.seekTime);
        }
      });
      origSetActionHandler('seekforward', null);
      origSetActionHandler('seekbackward', null);
    } catch (e) {}
  }

  function wireMediaSession() {
    if (mediaSessionWired) return;
    try {
      if (!('mediaSession' in navigator) || !navigator.mediaSession) return;
      mediaSessionWired = true;
      origSetActionHandler = navigator.mediaSession.setActionHandler.bind(navigator.mediaSession);
      applyKongMediaHandlers();

      navigator.mediaSession.setActionHandler = function(action, handler) {
        if (action === 'seekforward' || action === 'seekbackward') {
          try { origSetActionHandler(action, null); } catch (e) {}
          return;
        }
        if (action === 'nexttrack' || action === 'previoustrack' || action === 'play' || action === 'pause') {
          return;
        }
        try { origSetActionHandler(action, handler); } catch (e) {}
      };
    } catch (e) {}
  }

  window.__kongSetMetadata = function(title, artist, artUrl) {
    try {
      wireMediaSession();
      applyKongMediaHandlers();
      if ('mediaSession' in navigator && typeof MediaMetadata !== 'undefined') {
        var arts = artUrl ? [{ src: artUrl, sizes: '480x360', type: 'image/jpeg' }] : [];
        navigator.mediaSession.metadata = new MediaMetadata({
          title: title || 'KONG_TUBE',
          artist: artist || 'YouTube',
          album: 'KONG_TUBE',
          artwork: arts
        });
      }
    } catch (e) {}
  };

  wireMediaSession();

  // 6. Main 450ms Telemetry, End-of-Track & Ad-Killer Loop
  setInterval(function() {
    injectCleanCSS();
    wireMediaSession();
    if (skipAnyAd()) return;

    var v = getVideo();
    if (!v) return;
    bindVideoGuards(v);

    var mp = getPlayer();
    disableYouTubeAutonav(mp);
    var pState = getPlayerState(mp);

    var cur = (isFinite(v.currentTime) && v.currentTime >= 0) ? v.currentTime : 0;
    if (cur <= 0 && mp && typeof mp.getCurrentTime === 'function') {
      try {
        var mpCur = mp.getCurrentTime();
        if (isFinite(mpCur) && mpCur >= 0) cur = mpCur;
      } catch (e) {}
    }
    var dur = (isFinite(v.duration) && v.duration > 0) ? v.duration : 0;
    if (dur <= 0 && mp && typeof mp.getDuration === 'function') {
      try {
        var mpDur = mp.getDuration();
        if (isFinite(mpDur) && mpDur > 0) dur = mpDur;
      } catch (e) {}
    }
    var playing = !v.paused && !v.ended && v.readyState >= 2;
    var vid = currentUrlVideoId();

    // Mark that the newly requested video has genuinely progressed (prevents stale previous-track end cascade!)
    if ((!targetVideoId || vid === targetVideoId) && !v.ended && dur > 3) {
      if ((cur > 0.2 && cur < dur - 1.5) || (playing && cur < dur - 1.0)) {
        hasProgressedForTarget = true;
      }
    }

    // Multi-signal reliable end-of-track detection (handles HLS duration rounding + YouTube ENDED state 0)
    var nearEnd = (dur > 5 && cur >= dur - 0.65);
    var hlsEarlyStop = (dur > 5 && cur >= dur - 1.8 && v.paused && !userPaused && hasProgressedForTarget);
    if ((v.ended || pState === 0 || nearEnd || hlsEarlyStop) && canEmitEndedFor(vid)) {
      emitEnded(vid);
      return;
    }

    // Sync MediaSession position state for CarPlay / Lock Screen scrubber
    var now = Date.now();
    if (now - lastPosStateAt >= 2000 && dur > 0 && isFinite(dur) && isFinite(cur)) {
      lastPosStateAt = now;
      try {
        if ('mediaSession' in navigator && typeof navigator.mediaSession.setPositionState === 'function') {
          navigator.mediaSession.setPositionState({
            duration: dur,
            playbackRate: desiredSpeed || 1.0,
            position: Math.max(0, Math.min(dur, cur))
          });
        }
      } catch (e) {}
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

  document.addEventListener('DOMContentLoaded', injectCleanCSS);
})();
"""#
}

// MARK: - Weak WKScriptMessageHandler Proxy (Prevents Retain Cycle)

private final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    weak var target: YouTubeWebEngine?
    init(target: YouTubeWebEngine) { self.target = target }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        Task { @MainActor in
            self.target?.handleScriptMessage(message.body)
        }
    }
}

// MARK: - Reparentable WKWebView SwiftUI Host (Never Reloads When Switching Between Hidden & Video Stage!)

struct PersistentWebStageView: UIViewRepresentable {
    let webView: WKWebView
    let isActiveHost: Bool

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = .black
        container.clipsToBounds = true
        attachIfActive(to: container)
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        attachIfActive(to: uiView)
    }

    private func attachIfActive(to container: UIView) {
        guard isActiveHost else { return }
        if webView.superview !== container {
            webView.removeFromSuperview()
            webView.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(webView)
            NSLayoutConstraint.activate([
                webView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                webView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                webView.topAnchor.constraint(equalTo: container.topAnchor),
                webView.bottomAnchor.constraint(equalTo: container.bottomAnchor)
            ])
        }
    }
}
