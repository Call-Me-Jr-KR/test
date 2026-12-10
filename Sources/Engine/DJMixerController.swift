import Foundation
import SwiftUI
import UIKit
import WebKit

// MARK: - Deck Identifier

enum DJDeckID: String, CaseIterable {
    case a = "A"
    case b = "B"
}

// MARK: - Single DJ Deck Engine (Independent Ad-Free WKWebView + Real Web Audio 3-Band EQ & Gain DSP)

@MainActor
final class DJDeckEngine: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    let deckId: DJDeckID
    let webView: WKWebView

    @Published var track: VideoTrack? = nil
    @Published var isPlaying: Bool = false
    @Published var isLoading: Bool = false
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var vuLevel: Double = 0 // 0.0 ... 1.0 live audio meter
    @Published var webAudioActive: Bool = false

    // DSP & DJ Parameters
    @Published var deckGain: Double = 1.0          // 0.0 ... 1.0 channel fader
    @Published var eqLowDb: Double = 0.0           // -18 ... +12 dB (Bass 200Hz)
    @Published var eqMidDb: Double = 0.0           // -18 ... +12 dB (Mid 1000Hz)
    @Published var eqHighDb: Double = 0.0          // -18 ... +12 dB (Treble 3800Hz)
    @Published var tempoRate: Double = 1.0         // 0.75 ... 1.25 (-25% ... +25%)
    @Published var keyLock: Bool = true            // preservesPitch
    @Published var baseBPM: Double = 124.0         // User-tapped or default base BPM
    @Published var hotCues: [Double?] = [nil, nil, nil]
    @Published var loopActive: Bool = false
    @Published var loopLengthSec: Double = 4.0
    @Published var loopStartSec: Double = 0.0

    var effectiveBPM: Double { baseBPM * tempoRate }

    var onWillPlay: (() -> Void)?

    private var hasLoadedOrigin = false
    private var activeVideoId = ""
    private var crossfadeMultiplier: Double = 1.0
    private var weakHandler: DJWeakScriptHandler?
    private var tapTimestamps: [Date] = []

    private static let mobileSafariUA =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 18_3 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Mobile/15E148 Safari/604.1"

    init(deckId: DJDeckID) {
        self.deckId = deckId

        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.allowsAirPlayForMediaPlayback = false
        config.allowsPictureInPictureMediaPlayback = false
        config.mediaTypesRequiringUserActionForPlayback = []
        config.websiteDataStore = .default()

        let ucc = WKUserContentController()
        let script = WKUserScript(
            source: Self.djInjectedJS,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        )
        ucc.addUserScript(script)
        config.userContentController = ucc

        let wv = WKWebView(frame: CGRect(x: 0, y: 0, width: 240, height: 135), configuration: config)
        wv.customUserAgent = Self.mobileSafariUA
        wv.isOpaque = false
        wv.backgroundColor = .black
        wv.scrollView.isScrollEnabled = false
        self.webView = wv

        super.init()

        let proxy = DJWeakScriptHandler(target: self)
        self.weakHandler = proxy
        ucc.add(proxy, name: "kongDJ")
        wv.navigationDelegate = self
        wv.uiDelegate = self

        installContentBlocker()
    }

    // MARK: - Track Loading & Transport

    func loadTrack(_ newTrack: VideoTrack, autoPlay: Bool = false) {
        track = newTrack
        activeVideoId = newTrack.id
        isLoading = true
        isPlaying = false
        currentTime = 0
        duration = 0
        vuLevel = 0
        hotCues = [nil, nil, nil]
        loopActive = false

        let escaped = newTrack.id.replacingOccurrences(of: "'", with: "")
        let isOnYT = (webView.url?.host?.lowercased().contains("youtube.com") == true)
        if hasLoadedOrigin && isOnYT {
            let js = "window.__djLoad && window.__djLoad('\(escaped)', \(autoPlay ? "true" : "false"), \(tempoRate), \(keyLock ? "true" : "false"));"
            webView.evaluateJavaScript(js) { [weak self] res, err in
                Task { @MainActor in
                    guard let self else { return }
                    if err != nil || (res as? Bool) != true {
                        self.loadWatchDirectly(videoId: escaped)
                    }
                }
            }
        } else {
            loadWatchDirectly(videoId: escaped)
        }
        pushDSP()
    }

    private func loadWatchDirectly(videoId: String) {
        guard let url = URL(string: "https://m.youtube.com/watch?v=\(videoId)") else { return }
        var req = URLRequest(url: url)
        req.setValue("https://m.youtube.com/", forHTTPHeaderField: "Referer")
        webView.load(req)
    }

    func play() {
        guard track != nil else { return }
        onWillPlay?()
        AudioSessionManager.shared.activateSession()
        isPlaying = true
        webView.evaluateJavaScript("window.__djCmd && window.__djCmd('play');", completionHandler: nil)
        pushDSP()
    }

    func pause() {
        isPlaying = false
        vuLevel = 0
        webView.evaluateJavaScript("window.__djCmd && window.__djCmd('pause');", completionHandler: nil)
    }

    func togglePlay() {
        if isPlaying { pause() } else { play() }
    }

    func seek(to seconds: Double) {
        guard seconds.isFinite else { return }
        let clamped = duration > 0 ? max(0, min(duration, seconds)) : max(0, seconds)
        currentTime = clamped
        webView.evaluateJavaScript("window.__djSeek && window.__djSeek(\(clamped));", completionHandler: nil)
    }

    func nudge(by delta: Double) {
        seek(to: currentTime + delta)
    }

    // MARK: - Hot Cues & Auto Loop

    func triggerHotCue(index: Int) {
        guard (0..<hotCues.count).contains(index), track != nil else { return }
        if let saved = hotCues[index] {
            seek(to: saved)
            if !isPlaying { play() }
        } else {
            hotCues[index] = currentTime
        }
    }

    func clearHotCue(index: Int) {
        guard (0..<hotCues.count).contains(index) else { return }
        hotCues[index] = nil
    }

    func toggleLoop(lengthSec: Double) {
        if loopActive && abs(loopLengthSec - lengthSec) < 0.1 {
            loopActive = false
            webView.evaluateJavaScript("window.__djSetLoop && window.__djSetLoop(false, 0, 0);", completionHandler: nil)
        } else {
            loopLengthSec = lengthSec
            loopStartSec = currentTime
            loopActive = true
            let end = loopStartSec + lengthSec
            webView.evaluateJavaScript("window.__djSetLoop && window.__djSetLoop(true, \(loopStartSec), \(end));", completionHandler: nil)
        }
    }

    // MARK: - BPM Tap & Sync

    func tapBPM() {
        let now = Date()
        if let last = tapTimestamps.last, now.timeIntervalSince(last) > 2.2 {
            tapTimestamps.removeAll()
        }
        tapTimestamps.append(now)
        if tapTimestamps.count > 6 {
            tapTimestamps.removeFirst()
        }
        guard tapTimestamps.count >= 2 else { return }
        var total: TimeInterval = 0
        for i in 1..<tapTimestamps.count {
            total += tapTimestamps[i].timeIntervalSince(tapTimestamps[i - 1])
        }
        let avg = total / Double(tapTimestamps.count - 1)
        guard avg > 0.25 && avg < 1.5 else { return }
        let measured = 60.0 / avg
        // Store base BPM normalized by current tempoRate so changing tempo scales cleanly
        let computedBase = max(60, min(200, measured / max(0.5, tempoRate)))
        baseBPM = computedBase.rounded()
    }

    func syncTempo(toTargetBPM targetBPM: Double) {
        guard baseBPM > 40, targetBPM > 40 else { return }
        let ratio = targetBPM / baseBPM
        setTempoRate(max(0.75, min(1.25, ratio)))
    }

    // MARK: - DSP Parameters

    func setCrossfadeMultiplier(_ mult: Double) {
        crossfadeMultiplier = max(0, min(1, mult))
        pushDSP()
    }

    func setDeckGain(_ val: Double) {
        deckGain = max(0, min(1, val))
        pushDSP()
    }

    func setEQLow(_ db: Double) {
        eqLowDb = max(-18, min(12, db))
        pushDSP()
    }

    func setEQMid(_ db: Double) {
        eqMidDb = max(-18, min(12, db))
        pushDSP()
    }

    func setEQHigh(_ db: Double) {
        eqHighDb = max(-18, min(12, db))
        pushDSP()
    }

    func resetEQ() {
        eqLowDb = 0
        eqMidDb = 0
        eqHighDb = 0
        pushDSP()
    }

    func setTempoRate(_ rate: Double) {
        tempoRate = max(0.75, min(1.25, rate))
        pushDSP()
    }

    func toggleKeyLock() {
        keyLock.toggle()
        pushDSP()
    }

    func pushDSP() {
        let finalGain = max(0, min(1, deckGain * crossfadeMultiplier))
        let js = """
        window.__djDSP && window.__djDSP(\(finalGain), \(eqLowDb), \(eqMidDb), \(eqHighDb), \(tempoRate), \(keyLock ? "true" : "false"));
        """
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if webView.url?.host?.lowercased().contains("youtube.com") == true {
            hasLoadedOrigin = true
            let escaped = activeVideoId.replacingOccurrences(of: "'", with: "")
            let js = "window.__djInitPage && window.__djInitPage('\(escaped)', \(isPlaying ? "true" : "false"));"
            webView.evaluateJavaScript(js, completionHandler: nil)
            pushDSP()
        }
    }

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        nil
    }

    fileprivate func handleScriptMessage(_ body: Any) {
        guard let dict = body as? [String: Any],
              let type = dict["type"] as? String else { return }
        if type == "state" {
            let vid = (dict["videoId"] as? String) ?? ""
            if !activeVideoId.isEmpty && !vid.isEmpty && vid != activeVideoId { return }
            let playing = (dict["playing"] as? Bool) ?? false
            let cur = (dict["currentTime"] as? Double) ?? 0
            let dur = (dict["duration"] as? Double) ?? 0
            let level = (dict["vu"] as? Double) ?? 0
            let dspOn = (dict["dsp"] as? Bool) ?? false

            isPlaying = playing
            if cur.isFinite && cur >= 0 { currentTime = cur }
            if dur.isFinite && dur > 0 { duration = dur }
            if playing || dur > 0 { isLoading = false }
            vuLevel = playing ? max(0, min(1, level)) : 0
            webAudioActive = dspOn
        }
    }

    private func installContentBlocker() {
        let rules: [[String: Any]] = [
            ["trigger": ["url-filter": "^https?://.*doubleclick\\.net/"], "action": ["type": "block"]],
            ["trigger": ["url-filter": "^https?://.*googlesyndication\\.com/"], "action": ["type": "block"]],
            ["trigger": ["url-filter": "^https?://.*googleadservices\\.com/"], "action": ["type": "block"]],
            ["trigger": ["url-filter": "^https?://.*imasdk\\.googleapis\\.com/"], "action": ["type": "block"]],
            ["trigger": ["url-filter": "^https?://.*youtube\\.com/pagead/"], "action": ["type": "block"]],
            ["trigger": ["url-filter": "^https?://.*youtube\\.com/api/stats/ads"], "action": ["type": "block"]],
            ["trigger": ["url-filter": "^https?://.*youtube\\.com/get_midroll_info"], "action": ["type": "block"]]
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: rules),
              let jsonStr = String(data: data, encoding: .utf8) else { return }
        WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "kong_dj_adblock",
            encodedContentRuleList: jsonStr
        ) { [weak self] ruleList, _ in
            guard let self, let ruleList else { return }
            Task { @MainActor in
                self.webView.configuration.userContentController.add(ruleList)
            }
        }
    }

    // MARK: - Injected DJ Engine JS (Ad Pruner + Real Web Audio 3-Band EQ / Gain / VU / Loop / Tempo)

    private static let djInjectedJS = #"""
(function() {
  if (window.__kongDJInstalled) return;
  window.__kongDJInstalled = true;

  var targetVid = '';
  var wantPlay = false;
  var dspGain = 1.0;
  var dspLow = 0.0;
  var dspMid = 0.0;
  var dspHigh = 0.0;
  var dspRate = 1.0;
  var dspKeyLock = true;
  var loopOn = false;
  var loopStart = 0;
  var loopEnd = 0;

  // Web Audio DSP Graph (wired safely ONLY on same-origin blob: streams so cross-origin HLS never mutes!)
  var audioCtx = null;
  var srcNode = null;
  var srcVideo = null;
  var lowNode = null;
  var midNode = null;
  var highNode = null;
  var gainNode = null;
  var analyser = null;
  var vuBuf = null;
  var dspWired = false;

  function post(p) {
    try {
      if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.kongDJ) {
        window.webkit.messageHandlers.kongDJ.postMessage(p);
      }
    } catch (e) {}
  }

  try { if (navigator.audioSession) navigator.audioSession.type = 'playback'; } catch (e) {}

  // Ad Pruner
  function stripAds(o) {
    if (!o || typeof o !== 'object') return o;
    try { delete o.adPlacements; delete o.playerAds; delete o.adSlots; delete o.adBreakParams; } catch (e) {}
    return o;
  }
  try {
    var origFetch = window.fetch;
    if (origFetch) {
      window.fetch = function(input, init) {
        var url = (typeof input === 'string') ? input : (input && input.url ? input.url : '');
        var p = origFetch.apply(this, arguments);
        if (url && (url.indexOf('/youtubei/v1/player') !== -1 || url.indexOf('/youtubei/v1/next') !== -1)) {
          return p.then(function(resp) {
            try {
              if (!resp || !resp.ok || resp.status === 204) return resp;
              return resp.clone().json().then(function(j) {
                stripAds(j);
                var h = new Headers(resp.headers);
                h.delete('content-encoding');
                h.delete('content-length');
                return new Response(JSON.stringify(j), { status: resp.status, statusText: resp.statusText, headers: h });
              }).catch(function() { return resp; });
            } catch (e) { return resp; }
          });
        }
        return p;
      };
    }
  } catch (e) {}
  try {
    var origParse = JSON.parse;
    JSON.parse = function(t, r) {
      var res = origParse.apply(this, arguments);
      if (res && typeof res === 'object' && (res.adPlacements || res.playerAds || res.adSlots)) stripAds(res);
      return res;
    };
  } catch (e) {}

  function getVideo() {
    return document.querySelector('video.html5-main-video') || document.querySelector('video');
  }
  function getPlayer() {
    return document.getElementById('movie_player');
  }
  function currentVid() {
    try {
      var mp = getPlayer();
      if (mp && typeof mp.getVideoData === 'function') {
        var vd = mp.getVideoData();
        if (vd && vd.video_id && vd.video_id.length === 11) return vd.video_id;
      }
    } catch (e) {}
    return targetVid;
  }
  function isAd() {
    var mp = getPlayer();
    return !!(mp && (mp.classList.contains('ad-showing') || mp.classList.contains('ad-interrupting')));
  }

  function ensureWebAudio(v) {
    if (!v) return;
    // CRITICAL: Only wire createMediaElementSource on same-origin blob: streams (MSE/ManagedMediaSource on iOS 17.1+ / 27)
    // so non-blob cross-origin HLS streams are NEVER silenced by CORS!
    var src = v.currentSrc || v.src || '';
    if (src.indexOf('blob:') !== 0) return;
    if (dspWired && srcVideo === v) {
      if (audioCtx && audioCtx.state === 'suspended') {
        try { audioCtx.resume(); } catch (e) {}
      }
      return;
    }
    try {
      var AC = window.AudioContext || window.webkitAudioContext;
      if (!AC) return;
      if (!audioCtx) audioCtx = new AC();
      if (audioCtx.state === 'suspended') {
        try { audioCtx.resume(); } catch (e) {}
      }
      if (srcNode) { try { srcNode.disconnect(); } catch (e) {} }
      srcNode = audioCtx.createMediaElementSource(v);
      srcVideo = v;

      lowNode = audioCtx.createBiquadFilter();
      lowNode.type = 'lowshelf';
      lowNode.frequency.value = 200;

      midNode = audioCtx.createBiquadFilter();
      midNode.type = 'peaking';
      midNode.frequency.value = 1000;
      midNode.Q.value = 1.0;

      highNode = audioCtx.createBiquadFilter();
      highNode.type = 'highshelf';
      highNode.frequency.value = 3800;

      gainNode = audioCtx.createGain();
      analyser = audioCtx.createAnalyser();
      analyser.fftSize = 256;
      vuBuf = new Uint8Array(analyser.frequencyBinCount);

      srcNode.connect(lowNode);
      lowNode.connect(midNode);
      midNode.connect(highNode);
      highNode.connect(gainNode);
      gainNode.connect(analyser);
      analyser.connect(audioCtx.destination);
      dspWired = true;
      applyDSPToNodes(v);
    } catch (e) {}
  }

  function applyDSPToNodes(v) {
    if (dspWired && audioCtx) {
      var t = audioCtx.currentTime;
      try { lowNode.gain.setTargetAtTime(dspLow, t, 0.02); } catch (e) {}
      try { midNode.gain.setTargetAtTime(dspMid, t, 0.02); } catch (e) {}
      try { highNode.gain.setTargetAtTime(dspHigh, t, 0.02); } catch (e) {}
      try { gainNode.gain.setTargetAtTime(dspGain, t, 0.02); } catch (e) {}
    }
    var mp = getPlayer();
    if (mp && typeof mp.setVolume === 'function') {
      try { mp.setVolume(Math.round(dspGain * 100)); } catch (e) {}
    }
    if (v && !isAd()) {
      v.muted = (dspGain <= 0.005);
      try { v.playbackRate = dspRate; } catch (e) {}
      try {
        if ('preservesPitch' in v) v.preservesPitch = dspKeyLock;
        if ('webkitPreservesPitch' in v) v.webkitPreservesPitch = dspKeyLock;
      } catch (e) {}
    }
  }

  function readVU(v) {
    if (!v || v.paused || v.ended || dspGain <= 0.01) return 0;
    if (dspWired && analyser && vuBuf) {
      try {
        analyser.getByteTimeDomainData(vuBuf);
        var sum = 0;
        for (var i = 0; i < vuBuf.length; i++) {
          var d = (vuBuf[i] - 128) / 128.0;
          sum += d * d;
        }
        return Math.min(1, Math.sqrt(sum / vuBuf.length) * 3.2);
      } catch (e) {}
    }
    // Smooth fallback visual meter when running on non-blob HLS
    return Math.min(1, (0.35 + 0.45 * Math.abs(Math.sin(Date.now() * 0.009))) * dspGain);
  }

  window.__djDSP = function(gain, low, mid, high, rate, keyLock) {
    dspGain = gain;
    dspLow = low;
    dspMid = mid;
    dspHigh = high;
    dspRate = rate;
    dspKeyLock = !!keyLock;
    var v = getVideo();
    if (v) {
      ensureWebAudio(v);
      applyDSPToNodes(v);
    }
  };

  window.__djSetLoop = function(on, start, end) {
    loopOn = !!on;
    loopStart = start || 0;
    loopEnd = end || 0;
  };

  window.__djLoad = function(vid, autoPlay, rate, keyLock) {
    targetVid = vid || '';
    wantPlay = !!autoPlay;
    dspRate = rate || 1.0;
    dspKeyLock = !!keyLock;
    loopOn = false;
    try {
      var mp = getPlayer();
      if (mp && typeof mp.loadVideoById === 'function') {
        if (wantPlay) {
          mp.loadVideoById(vid);
        } else if (typeof mp.cueVideoById === 'function') {
          mp.cueVideoById(vid);
        } else {
          mp.loadVideoById(vid);
          setTimeout(function() { if (!wantPlay) { try { mp.pauseVideo(); } catch (e) {} } }, 400);
        }
        return true;
      }
    } catch (e) {}
    return false;
  };

  window.__djInitPage = function(vid, autoPlay) {
    targetVid = vid || '';
    wantPlay = !!autoPlay;
    var tries = 0;
    var tm = setInterval(function() {
      tries++;
      var v = getVideo();
      if (v) {
        v.setAttribute('playsinline', '');
        v.setAttribute('webkit-playsinline', '');
        ensureWebAudio(v);
        applyDSPToNodes(v);
        if (wantPlay && v.paused) {
          try { v.play(); } catch (e) {}
        } else if (!wantPlay && !v.paused) {
          try { v.pause(); } catch (e) {}
        }
        if ((wantPlay && !v.paused) || (!wantPlay && v.readyState >= 1) || tries > 20) {
          clearInterval(tm);
        }
      }
      if (tries > 25) clearInterval(tm);
    }, 250);
  };

  window.__djCmd = function(cmd) {
    var v = getVideo();
    var mp = getPlayer();
    if (cmd === 'play') {
      wantPlay = true;
      if (v) {
        ensureWebAudio(v);
        applyDSPToNodes(v);
        if (v.paused) { try { v.play(); } catch (e) {} }
      } else if (mp && typeof mp.playVideo === 'function') {
        try { mp.playVideo(); } catch (e) {}
      }
    } else if (cmd === 'pause') {
      wantPlay = false;
      if (v && !v.paused) { try { v.pause(); } catch (e) {} }
      if (mp && typeof mp.pauseVideo === 'function') { try { mp.pauseVideo(); } catch (e) {} }
    }
  };

  window.__djSeek = function(sec) {
    var v = getVideo();
    var mp = getPlayer();
    if (v && isFinite(sec)) {
      try { v.currentTime = sec; } catch (e) {}
    } else if (mp && typeof mp.seekTo === 'function') {
      try { mp.seekTo(sec, true); } catch (e) {}
    }
  };

  // High-frequency loop & telemetry (120ms for tight auto-looping & smooth VU meter)
  setInterval(function() {
    var v = getVideo();
    if (!v) return;
    if (isAd()) {
      v.muted = true;
      if (isFinite(v.duration) && v.duration > 0 && v.duration < 180) {
        try { v.currentTime = v.duration; } catch (e) {}
      }
      return;
    }
    ensureWebAudio(v);
    applyDSPToNodes(v);

    var cur = isFinite(v.currentTime) ? v.currentTime : 0;
    if (loopOn && loopEnd > loopStart + 0.5 && cur >= loopEnd) {
      try { v.currentTime = loopStart; } catch (e) {}
      cur = loopStart;
    }

    var mp = getPlayer();
    var dur = (isFinite(v.duration) && v.duration > 0) ? v.duration : 0;
    if (dur <= 0 && mp && typeof mp.getDuration === 'function') {
      try { var d = mp.getDuration(); if (isFinite(d) && d > 0) dur = d; } catch (e) {}
    }
    post({
      type: 'state',
      videoId: currentVid(),
      playing: !v.paused && !v.ended && v.readyState >= 2,
      currentTime: cur,
      duration: dur,
      vu: readVU(v),
      dsp: dspWired
    });
  }, 150);
})();
"""#
}

private final class DJWeakScriptHandler: NSObject, WKScriptMessageHandler {
    weak var target: DJDeckEngine?
    init(target: DJDeckEngine) { self.target = target }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        Task { @MainActor in
            self.target?.handleScriptMessage(message.body)
        }
    }
}

// MARK: - 2-Deck DJ Mixer Controller (Crossfader + Equal-Power Curve + Auto-Mix)

@MainActor
final class DJMixerController: ObservableObject {
    let deckA: DJDeckEngine
    let deckB: DJDeckEngine

    /// -1.0 = 100% Deck A, 0.0 = 50/50 Center, +1.0 = 100% Deck B
    @Published var crossfader: Double = 0.0
    @Published var isAutoMixing: Bool = false

    private var autoMixTask: Task<Void, Never>?

    init(onDeckPlay: @escaping () -> Void) {
        self.deckA = DJDeckEngine(deckId: .a)
        self.deckB = DJDeckEngine(deckId: .b)
        self.deckA.onWillPlay = onDeckPlay
        self.deckB.onWillPlay = onDeckPlay
        applyCrossfader(0.0)
    }

    func setCrossfader(_ value: Double) {
        autoMixTask?.cancel()
        isAutoMixing = false
        applyCrossfader(value)
    }

    private func applyCrossfader(_ value: Double) {
        let clamped = max(-1.0, min(1.0, value))
        crossfader = clamped
        // Equal-power crossfade curve (keeps center mix punchy without volume dip!)
        let norm = (clamped + 1.0) / 2.0 // 0.0 (A) ... 1.0 (B)
        let multA = cos(norm * .pi / 2.0)
        let multB = sin(norm * .pi / 2.0)
        deckA.setCrossfadeMultiplier(multA)
        deckB.setCrossfadeMultiplier(multB)
    }

    /// Smoothly crossfades from the active side to the opposite deck over 4 seconds!
    func startAutoCrossfade() {
        if isAutoMixing {
            autoMixTask?.cancel()
            isAutoMixing = false
            return
        }
        let target: Double = crossfader <= 0 ? 1.0 : -1.0
        let start = crossfader
        // Auto-start target deck if it has a track and is paused
        if target > 0 && deckB.track != nil && !deckB.isPlaying {
            deckB.play()
        } else if target < 0 && deckA.track != nil && !deckA.isPlaying {
            deckA.play()
        }

        isAutoMixing = true
        autoMixTask?.cancel()
        autoMixTask = Task { @MainActor [weak self] in
            let steps = 40
            let stepNs: UInt64 = 100_000_000 // 4.0s total
            for step in 1...steps {
                try? await Task.sleep(nanoseconds: stepNs)
                guard let self, !Task.isCancelled else { return }
                let progress = Double(step) / Double(steps)
                self.applyCrossfader(start + (target - start) * progress)
            }
            guard let self else { return }
            self.isAutoMixing = false
        }
    }

    func pauseBoth() {
        autoMixTask?.cancel()
        isAutoMixing = false
        deckA.pause()
        deckB.pause()
    }
}

// MARK: - Hidden Persistent Host for DJ Deck WKWebViews

struct DJWebHostView: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = .black
        attach(to: container)
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        attach(to: uiView)
    }

    private func attach(to container: UIView) {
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
