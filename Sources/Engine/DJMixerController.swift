import AVFoundation
import Foundation
import SwiftUI
import UIKit
import WebKit

// MARK: - Deck Identifier & Automix Style

enum DJDeckID: String, CaseIterable {
    case a = "A"
    case b = "B"
}

enum DJAutomixStyle: String, CaseIterable, Identifiable {
    case smooth = "Smooth"
    case filterSweep = "Filter"
    case bassSwap = "Bass Swap"
    var id: String { rawValue }
}

enum DJSamplerPad: String, CaseIterable, Identifiable {
    case airhorn = "AIR HORN"
    case laser = "LASER"
    case siren = "SIREN"
    case riser = "RISER"
    case kick = "808 KICK"
    case clap = "CLAP"
    case hihat = "HI-HAT"
    case crash = "CRASH"

    var id: String { rawValue }
    var jsKey: String {
        switch self {
        case .airhorn: return "airhorn"
        case .laser: return "laser"
        case .siren: return "siren"
        case .riser: return "riser"
        case .kick: return "kick"
        case .clap: return "clap"
        case .hihat: return "hihat"
        case .crash: return "crash"
        }
    }
    var icon: String {
        switch self {
        case .airhorn: return "megaphone.fill"
        case .laser: return "bolt.fill"
        case .siren: return "bell.and.waves.left.and.right.fill"
        case .riser: return "chart.line.uptrend.xyaxis"
        case .kick: return "circle.circle.fill"
        case .clap: return "hands.clap.fill"
        case .hihat: return "sparkles"
        case .crash: return "burst.fill"
        }
    }
}

// MARK: - Shared Single-WebView Dual-Deck Host (Allows Deck A & Deck B to Play SIMULTANEOUSLY on iOS!)
// Why: On iOS WebKit, two separate WKWebViews interrupt & pause each other's audio.
// Hosting Deck A and Deck B as two same-origin iframes inside ONE https://m.youtube.com/robots.txt WKWebView
// puts both <video> elements inside the SAME WebContent process & AudioSession so BOTH play together!

@MainActor
final class DJSharedWebHost: NSObject, WKNavigationDelegate, WKUIDelegate {
    let webView: WKWebView
    weak var deckA: DJDeckEngine?
    weak var deckB: DJDeckEngine?

    private var isHostReady = false
    private var pendingJSQueue: [String] = []
    private var weakHandler: DJHostScriptHandler?

    private static let mobileSafariUA =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 18_3 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Mobile/15E148 Safari/604.1"

    override init() {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.allowsAirPlayForMediaPlayback = false
        config.allowsPictureInPictureMediaPlayback = false
        config.mediaTypesRequiringUserActionForPlayback = []
        config.websiteDataStore = .default()

        let ucc = WKUserContentController()
        // Runs in BOTH top frame (host) AND both deck iframes (forMainFrameOnly: false)
        let script = WKUserScript(
            source: Self.dualDeckInjectedJS,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        )
        ucc.addUserScript(script)
        config.userContentController = ucc

        let wv = WKWebView(frame: CGRect(x: 0, y: 0, width: 320, height: 180), configuration: config)
        wv.customUserAgent = Self.mobileSafariUA
        wv.isOpaque = false
        wv.backgroundColor = .black
        wv.scrollView.isScrollEnabled = false
        self.webView = wv

        super.init()

        let proxy = DJHostScriptHandler(target: self)
        self.weakHandler = proxy
        ucc.add(proxy, name: "kongDJ")
        wv.navigationDelegate = self
        wv.uiDelegate = self

        installContentBlocker()
        bootSameOriginHost()
    }

    func bootSameOriginHost() {
        isHostReady = false
        // https://m.youtube.com/robots.txt is a real 200 OK same-origin page with ZERO CSP restrictions,
        // allowing two same-origin <iframe src="https://m.youtube.com/watch?v=..."> decks side-by-side!
        if let url = URL(string: "https://m.youtube.com/robots.txt") {
            webView.load(URLRequest(url: url))
        }
    }

    func eval(_ js: String) {
        if isHostReady {
            webView.evaluateJavaScript(js, completionHandler: nil)
        } else {
            pendingJSQueue.append(js)
        }
    }

    func enableSimultaneousAudioSession() {
        // Configure .playback with .mixWithOthers so iOS never pauses Deck A when Deck B starts
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true)
    }

    func restoreExclusiveAudioSession() {
        // Restore normal exclusive .playback session when DJ stops so main player Lock Screen works cleanly
        AudioSessionManager.shared.activateSession(forceCategory: true)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView.url?.host?.lowercased().contains("youtube.com") == true else { return }
        webView.evaluateJavaScript("window.__djMountHost && window.__djMountHost();") { [weak self] _, _ in
            Task { @MainActor in
                guard let self else { return }
                self.isHostReady = true
                let queued = self.pendingJSQueue
                self.pendingJSQueue.removeAll()
                for js in queued {
                    self.webView.evaluateJavaScript(js, completionHandler: nil)
                }
            }
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        bootSameOriginHost()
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
              let deckKey = dict["deck"] as? String else { return }
        if deckKey == "A" {
            deckA?.handleScriptMessage(dict)
        } else if deckKey == "B" {
            deckB?.handleScriptMessage(dict)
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

    // MARK: - Dual-Frame Injected JS (Top Host Coordinator + Per-Deck Iframe DSP Engine + Web Audio Sampler)

    private static let dualDeckInjectedJS = #"""
(function() {
  var isTop = (window.self === window.top);

  function postToSwift(payload) {
    try {
      if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.kongDJ) {
        window.webkit.messageHandlers.kongDJ.postMessage(payload);
      }
    } catch (e) {}
  }

  // =========================================================================
  // PART 1: TOP HOST WINDOW (https://m.youtube.com/robots.txt -> 2 Deck Iframes + Sampler)
  // =========================================================================
  if (isTop) {
    if (window.__kongDJHostInstalled) return;
    window.__kongDJHostInstalled = true;

    try { if (navigator.audioSession) navigator.audioSession.type = 'playback'; } catch (e) {}

    var hostMounted = false;
    var deckLoaded = { A: false, B: false };
    var deckReady = { A: false, B: false };
    var deckPending = { A: [], B: [] };
    var samplerCtx = null;

    function flushDeckPending(deckId) {
      var list = deckPending[deckId] || [];
      deckPending[deckId] = [];
      for (var i = 0; i < list.length; i++) {
        sendToDeckNow(deckId, list[i]);
      }
    }

    window.addEventListener('message', function(ev) {
      var d = ev.data;
      if (d && d.__kongDJReady && (d.__kongDJReady === 'A' || d.__kongDJReady === 'B')) {
        deckReady[d.__kongDJReady] = true;
        flushDeckPending(d.__kongDJReady);
      }
    });

    function getSamplerCtx() {
      var AC = window.AudioContext || window.webkitAudioContext;
      if (!AC) return null;
      if (!samplerCtx) samplerCtx = new AC();
      if (samplerCtx.state === 'suspended') { try { samplerCtx.resume(); } catch (e) {} }
      return samplerCtx;
    }

    window.__djMountHost = function() {
      if (hostMounted && document.getElementById('kong_deck_A') && document.getElementById('kong_deck_B')) {
        return true;
      }
      hostMounted = true;
      try {
        document.documentElement.style.cssText = 'margin:0;padding:0;width:100%;height:100%;background:#000;overflow:hidden;';
        document.body.innerHTML = '';
        document.body.style.cssText = 'margin:0;padding:0;width:100%;height:100%;background:#000;display:flex;flex-direction:row;overflow:hidden;';

        ['A', 'B'].forEach(function(id) {
          var f = document.createElement('iframe');
          f.id = 'kong_deck_' + id;
          f.name = 'kong_deck_' + id;
          f.setAttribute('allow', 'autoplay; encrypted-media; fullscreen');
          f.setAttribute('playsinline', '');
          f.style.cssText = 'width:50%;height:100%;border:0;background:#000;display:block;';
          f.src = 'about:blank';
          document.body.appendChild(f);
        });
      } catch (e) {}
      return true;
    };

    function getFrame(deckId) {
      return document.getElementById('kong_deck_' + deckId);
    }

    function sendToDeckNow(deckId, msg) {
      var f = getFrame(deckId);
      if (!f || !f.contentWindow) return;
      try {
        f.contentWindow.postMessage({ __kongDJDeckMsg: true, payload: msg }, '*');
      } catch (e) {}
    }

    function sendToDeck(deckId, msg) {
      if (deckReady[deckId]) {
        sendToDeckNow(deckId, msg);
      } else {
        if (msg.action === 'dsp') {
          deckPending[deckId] = (deckPending[deckId] || []).filter(function(m) { return m.action !== 'dsp'; });
        }
        deckPending[deckId].push(msg);
      }
    }

    window.__djHostLoad = function(deckId, vid, autoPlay, rate, keyLock) {
      window.__djMountHost();
      var f = getFrame(deckId);
      if (!f) return;
      if (deckLoaded[deckId] && deckReady[deckId]) {
        // Already on m.youtube.com inside this deck's iframe -> SPA switch without disturbing the other deck!
        sendToDeckNow(deckId, { action: 'load', vid: vid, autoPlay: !!autoPlay, rate: rate, keyLock: !!keyLock });
        return;
      }
      deckLoaded[deckId] = true;
      deckReady[deckId] = false;
      var savedDsp = (deckPending[deckId] || []).filter(function(m) { return m.action === 'dsp'; });
      deckPending[deckId] = [{ action: 'init', vid: vid, autoPlay: !!autoPlay, rate: rate, keyLock: !!keyLock }].concat(savedDsp);
      f.onload = function() {
        deckReady[deckId] = true;
        flushDeckPending(deckId);
      };
      f.src = 'https://m.youtube.com/watch?v=' + encodeURIComponent(vid);
    };

    window.__djHostCmd = function(deckId, cmd) {
      if (!deckLoaded[deckId]) return;
      sendToDeck(deckId, { action: 'cmd', cmd: cmd });
    };

    window.__djHostSeek = function(deckId, sec) {
      if (!deckLoaded[deckId]) return;
      sendToDeck(deckId, { action: 'seek', sec: sec });
    };

    window.__djHostLoop = function(deckId, on, start, end) {
      if (!deckLoaded[deckId]) return;
      sendToDeck(deckId, { action: 'loop', on: !!on, start: start, end: end });
    };

    window.__djHostDSP = function(deckId, gain, low, mid, high, flt, fxOn, fxX, fxY, rate, keyLock) {
      var msg = {
        action: 'dsp',
        gain: gain, low: low, mid: mid, high: high, flt: flt,
        fxOn: !!fxOn, fxX: fxX, fxY: fxY, rate: rate, keyLock: !!keyLock
      };
      if (deckLoaded[deckId]) {
        sendToDeck(deckId, msg);
      } else {
        deckPending[deckId] = (deckPending[deckId] || []).filter(function(m) { return m.action !== 'dsp'; });
        deckPending[deckId].push(msg);
      }
    };

    // Built-in Club DJ Web Audio Synthesizer (Zero-latency 8 Sampler Pads right in Top Host!)
    window.__djSample = function(kind, vol) {
      try {
        var ctx = getSamplerCtx();
        if (!ctx) return;
        var t = ctx.currentTime;
        var g = ctx.createGain();
        g.gain.setValueAtTime(vol || 0.75, t);
        g.connect(ctx.destination);

        if (kind === 'airhorn') {
          var freqs = [392, 493.88, 587.33];
          for (var i = 0; i < freqs.length; i++) {
            var o = ctx.createOscillator();
            o.type = 'sawtooth';
            o.frequency.setValueAtTime(freqs[i] * 0.94, t);
            o.frequency.exponentialRampToValueAtTime(freqs[i], t + 0.05);
            o.frequency.setValueAtTime(freqs[i], t + 0.65);
            var flt = ctx.createBiquadFilter();
            flt.type = 'bandpass';
            flt.frequency.value = 1400;
            var og = ctx.createGain();
            og.gain.setValueAtTime(0.001, t);
            og.gain.linearRampToValueAtTime(0.32, t + 0.02);
            og.gain.setValueAtTime(0.28, t + 0.55);
            og.gain.exponentialRampToValueAtTime(0.001, t + 0.85);
            o.connect(flt); flt.connect(og); og.connect(g);
            o.start(t); o.stop(t + 0.88);
          }
        } else if (kind === 'laser') {
          var o = ctx.createOscillator();
          o.type = 'sawtooth';
          o.frequency.setValueAtTime(1900, t);
          o.frequency.exponentialRampToValueAtTime(140, t + 0.38);
          var og = ctx.createGain();
          og.gain.setValueAtTime(0.6, t);
          og.gain.exponentialRampToValueAtTime(0.001, t + 0.4);
          o.connect(og); og.connect(g);
          o.start(t); o.stop(t + 0.42);
        } else if (kind === 'siren') {
          var o = ctx.createOscillator();
          o.type = 'triangle';
          o.frequency.setValueAtTime(520, t);
          o.frequency.linearRampToValueAtTime(1180, t + 0.35);
          o.frequency.linearRampToValueAtTime(520, t + 0.7);
          o.frequency.linearRampToValueAtTime(1180, t + 1.05);
          var og = ctx.createGain();
          og.gain.setValueAtTime(0.55, t);
          og.gain.exponentialRampToValueAtTime(0.001, t + 1.15);
          o.connect(og); og.connect(g);
          o.start(t); o.stop(t + 1.18);
        } else if (kind === 'riser') {
          var buf = ctx.createBuffer(1, ctx.sampleRate * 1.4, ctx.sampleRate);
          var d = buf.getChannelData(0);
          for (var i = 0; i < d.length; i++) d[i] = Math.random() * 2 - 1;
          var ns = ctx.createBufferSource();
          ns.buffer = buf;
          var flt = ctx.createBiquadFilter();
          flt.type = 'bandpass';
          flt.Q.value = 4.0;
          flt.frequency.setValueAtTime(220, t);
          flt.frequency.exponentialRampToValueAtTime(5200, t + 1.35);
          var og = ctx.createGain();
          og.gain.setValueAtTime(0.04, t);
          og.gain.exponentialRampToValueAtTime(0.85, t + 1.3);
          og.gain.exponentialRampToValueAtTime(0.001, t + 1.4);
          ns.connect(flt); flt.connect(og); og.connect(g);
          ns.start(t);
        } else if (kind === 'kick') {
          var o = ctx.createOscillator();
          o.type = 'sine';
          o.frequency.setValueAtTime(155, t);
          o.frequency.exponentialRampToValueAtTime(42, t + 0.14);
          var og = ctx.createGain();
          og.gain.setValueAtTime(1.0, t);
          og.gain.exponentialRampToValueAtTime(0.001, t + 0.38);
          o.connect(og); og.connect(g);
          o.start(t); o.stop(t + 0.4);
        } else if (kind === 'clap' || kind === 'hihat' || kind === 'crash') {
          var dur = kind === 'crash' ? 1.1 : (kind === 'clap' ? 0.18 : 0.07);
          var buf = ctx.createBuffer(1, Math.floor(ctx.sampleRate * dur), ctx.sampleRate);
          var d = buf.getChannelData(0);
          for (var i = 0; i < d.length; i++) d[i] = Math.random() * 2 - 1;
          var ns = ctx.createBufferSource();
          ns.buffer = buf;
          var flt = ctx.createBiquadFilter();
          flt.type = kind === 'clap' ? 'bandpass' : 'highpass';
          flt.frequency.value = kind === 'clap' ? 1350 : (kind === 'hihat' ? 7500 : 4200);
          var og = ctx.createGain();
          og.gain.setValueAtTime(kind === 'clap' ? 0.85 : 0.55, t);
          og.gain.exponentialRampToValueAtTime(0.001, t + dur);
          ns.connect(flt); flt.connect(og); og.connect(g);
          ns.start(t);
        }
      } catch (e) {}
    };

    return;
  }

  // =========================================================================
  // PART 2: CHILD DECK IFRAME (kong_deck_A or kong_deck_B on https://m.youtube.com)
  // =========================================================================
  var deckName = window.name || '';
  if (deckName !== 'kong_deck_A' && deckName !== 'kong_deck_B') return;
  var myDeck = (deckName === 'kong_deck_A') ? 'A' : 'B';

  if (window.__kongDJDeckInstalled) return;
  window.__kongDJDeckInstalled = true;

  var targetVid = '';
  var wantPlay = false;
  var dspGain = 1.0;
  var dspLow = 0.0;
  var dspMid = 0.0;
  var dspHigh = 0.0;
  var dspFilter = 0.0;
  var dspFxOn = false;
  var dspFxX = 0.5;
  var dspFxY = 0.0;
  var dspRate = 1.0;
  var dspKeyLock = true;
  var loopOn = false;
  var loopStart = 0;
  var loopEnd = 0;

  var audioCtx = null;
  var srcNode = null;
  var srcVideo = null;
  var lowNode = null;
  var midNode = null;
  var highNode = null;
  var colorFilter = null;
  var dryGain = null;
  var delayNode = null;
  var fbGain = null;
  var wetGain = null;
  var masterGain = null;
  var analyser = null;
  var vuBuf = null;
  var dspWired = false;

  // Prevent YouTube inside child iframes from hijacking MediaSession and pausing the sibling deck!
  try {
    if ('mediaSession' in navigator && navigator.mediaSession) {
      navigator.mediaSession.setActionHandler = function() {};
    }
  } catch (e) {}

  // Spoof visibility so neither deck ever gets auto-paused
  try {
    Object.defineProperty(document, 'hidden', { get: function() { return false; }, configurable: true });
    Object.defineProperty(document, 'visibilityState', { get: function() { return 'visible'; }, configurable: true });
  } catch (e) {}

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
    if (targetVid) return targetVid;
    try {
      var m = location.href.match(/[?&]v=([A-Za-z0-9_-]{11})/);
      if (m) return m[1];
    } catch (e) {}
    return '';
  }
  function isAd() {
    var mp = getPlayer();
    return !!(mp && (mp.classList.contains('ad-showing') || mp.classList.contains('ad-interrupting')));
  }

  function bindSimultaneousGuard(v) {
    if (!v || v.__kongDJGuard) return;
    v.__kongDJGuard = true;
    v.setAttribute('playsinline', '');
    v.setAttribute('webkit-playsinline', '');
    // CRITICAL: If iOS WebKit momentarily emits a pause when the sibling deck starts playing,
    // immediately resume this deck so BOTH tracks keep playing simultaneously!
    v.addEventListener('pause', function() {
      if (wantPlay && !v.ended && !isAd()) {
        setTimeout(function() { if (wantPlay && v.paused && !v.ended) { try { v.play(); } catch (e) {} } }, 40);
        setTimeout(function() { if (wantPlay && v.paused && !v.ended) { try { v.play(); } catch (e) {} } }, 180);
        setTimeout(function() { if (wantPlay && v.paused && !v.ended) { try { v.play(); } catch (e) {} } }, 450);
      }
    });
  }

  function ensureWebAudio(v) {
    if (!v) return;
    var src = v.currentSrc || v.src || '';
    // Wire Web Audio ONLY on same-origin blob: streams so non-blob cross-origin HLS never silences!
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
      if (audioCtx.state === 'suspended') { try { audioCtx.resume(); } catch (e) {} }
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

      colorFilter = audioCtx.createBiquadFilter();
      colorFilter.type = 'allpass';
      colorFilter.frequency.value = 1000;
      colorFilter.Q.value = 2.8;

      dryGain = audioCtx.createGain();
      delayNode = audioCtx.createDelay(1.0);
      delayNode.delayTime.value = 0.25;
      fbGain = audioCtx.createGain();
      fbGain.gain.value = 0.0;
      wetGain = audioCtx.createGain();
      wetGain.gain.value = 0.0;

      masterGain = audioCtx.createGain();
      analyser = audioCtx.createAnalyser();
      analyser.fftSize = 256;
      vuBuf = new Uint8Array(analyser.frequencyBinCount);

      srcNode.connect(lowNode);
      lowNode.connect(midNode);
      midNode.connect(highNode);
      highNode.connect(colorFilter);

      colorFilter.connect(dryGain);
      dryGain.connect(masterGain);

      colorFilter.connect(delayNode);
      delayNode.connect(fbGain);
      fbGain.connect(delayNode);
      delayNode.connect(wetGain);
      wetGain.connect(masterGain);

      masterGain.connect(analyser);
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
      try { masterGain.gain.setTargetAtTime(dspGain, t, 0.02); } catch (e) {}
      try {
        if (dspFilter < -0.04) {
          colorFilter.type = 'lowpass';
          var normL = 1.0 + dspFilter;
          colorFilter.frequency.setTargetAtTime(180 * Math.pow(80, normL), t, 0.025);
          colorFilter.Q.setTargetAtTime(3.0, t, 0.025);
        } else if (dspFilter > 0.04) {
          colorFilter.type = 'highpass';
          colorFilter.frequency.setTargetAtTime(70 * Math.pow(100, dspFilter), t, 0.025);
          colorFilter.Q.setTargetAtTime(3.0, t, 0.025);
        } else {
          colorFilter.type = 'allpass';
        }
      } catch (e) {}
      try {
        if (dspFxOn && dspFxY > 0.03) {
          delayNode.delayTime.setTargetAtTime(0.08 + dspFxX * 0.48, t, 0.03);
          fbGain.gain.setTargetAtTime(Math.min(0.72, dspFxY * 0.72), t, 0.03);
          wetGain.gain.setTargetAtTime(dspFxY * 0.85, t, 0.03);
        } else {
          fbGain.gain.setTargetAtTime(0.0, t, 0.04);
          wetGain.gain.setTargetAtTime(0.0, t, 0.04);
        }
      } catch (e) {}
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
        return Math.min(1, Math.sqrt(sum / vuBuf.length) * 3.4);
      } catch (e) {}
    }
    return Math.min(1, (0.35 + 0.45 * Math.abs(Math.sin(Date.now() * 0.009))) * dspGain);
  }

  function runInitWait(vid, autoPlay) {
    targetVid = vid || currentVid();
    wantPlay = !!autoPlay;
    var tries = 0;
    var tm = setInterval(function() {
      tries++;
      var v = getVideo();
      if (v) {
        bindSimultaneousGuard(v);
        ensureWebAudio(v);
        applyDSPToNodes(v);
        if (wantPlay && v.paused) {
          try { v.play(); } catch (e) {}
        } else if (!wantPlay && !v.paused) {
          try { v.pause(); } catch (e) {}
        }
        if ((wantPlay && !v.paused) || (!wantPlay && v.readyState >= 1) || tries > 22) {
          clearInterval(tm);
        }
      }
      if (tries > 28) clearInterval(tm);
    }, 220);
  }

  window.addEventListener('message', function(ev) {
    var data = ev.data;
    if (!data || !data.__kongDJDeckMsg || !data.payload) return;
    var m = data.payload;
    var v = getVideo();
    var mp = getPlayer();

    if (m.action === 'init') {
      dspRate = m.rate || 1.0;
      dspKeyLock = !!m.keyLock;
      runInitWait(m.vid, m.autoPlay);
    } else if (m.action === 'load') {
      targetVid = m.vid || '';
      wantPlay = !!m.autoPlay;
      dspRate = m.rate || 1.0;
      dspKeyLock = !!m.keyLock;
      loopOn = false;
      if (mp && typeof mp.loadVideoById === 'function') {
        try {
          if (wantPlay) {
            mp.loadVideoById(targetVid);
          } else if (typeof mp.cueVideoById === 'function') {
            mp.cueVideoById(targetVid);
          } else {
            mp.loadVideoById(targetVid);
            setTimeout(function() { if (!wantPlay) { try { mp.pauseVideo(); } catch (e) {} } }, 400);
          }
          runInitWait(targetVid, wantPlay);
          return;
        } catch (e) {}
      }
      location.href = 'https://m.youtube.com/watch?v=' + encodeURIComponent(targetVid);
    } else if (m.action === 'cmd') {
      if (m.cmd === 'play') {
        wantPlay = true;
        if (v) {
          bindSimultaneousGuard(v);
          ensureWebAudio(v);
          applyDSPToNodes(v);
          if (v.paused) { try { v.play(); } catch (e) {} }
        } else if (mp && typeof mp.playVideo === 'function') {
          try { mp.playVideo(); } catch (e) {}
        }
      } else if (m.cmd === 'pause') {
        wantPlay = false;
        if (v && !v.paused) { try { v.pause(); } catch (e) {} }
        if (mp && typeof mp.pauseVideo === 'function') { try { mp.pauseVideo(); } catch (e) {} }
      }
    } else if (m.action === 'seek') {
      if (v && isFinite(m.sec)) {
        try { v.currentTime = m.sec; } catch (e) {}
      } else if (mp && typeof mp.seekTo === 'function') {
        try { mp.seekTo(m.sec, true); } catch (e) {}
      }
    } else if (m.action === 'loop') {
      loopOn = !!m.on;
      loopStart = m.start || 0;
      loopEnd = m.end || 0;
    } else if (m.action === 'dsp') {
      dspGain = m.gain;
      dspLow = m.low;
      dspMid = m.mid;
      dspHigh = m.high;
      dspFilter = m.flt;
      dspFxOn = !!m.fxOn;
      dspFxX = m.fxX;
      dspFxY = m.fxY;
      dspRate = m.rate;
      dspKeyLock = !!m.keyLock;
      if (v) {
        ensureWebAudio(v);
        applyDSPToNodes(v);
      }
    }
  });

  // Announce ready to parent host immediately so queued init/play/DSP messages flush!
  try { window.top.postMessage({ __kongDJReady: myDeck }, '*'); } catch (e) {}

  // High-frequency telemetry + simultaneous playback watchdog + auto-loop (120ms)
  setInterval(function() {
    var v = getVideo();
    if (!v) return;
    bindSimultaneousGuard(v);
    if (isAd()) {
      v.muted = true;
      if (isFinite(v.duration) && v.duration > 0 && v.duration < 180) {
        try { v.currentTime = v.duration; } catch (e) {}
      }
      return;
    }
    ensureWebAudio(v);
    applyDSPToNodes(v);

    // Keep both tracks playing if user wants this deck playing and WebKit paused it
    if (wantPlay && v.paused && !v.ended && v.readyState >= 2) {
      try { v.play(); } catch (e) {}
    }

    var cur = isFinite(v.currentTime) ? v.currentTime : 0;
    if (loopOn && loopEnd > loopStart + 0.25 && cur >= loopEnd) {
      try { v.currentTime = loopStart; } catch (e) {}
      cur = loopStart;
    }

    var mp = getPlayer();
    var dur = (isFinite(v.duration) && v.duration > 0) ? v.duration : 0;
    if (dur <= 0 && mp && typeof mp.getDuration === 'function') {
      try { var d = mp.getDuration(); if (isFinite(d) && d > 0) dur = d; } catch (e) {}
    }
    postToSwift({
      deck: myDeck,
      type: 'state',
      videoId: currentVid(),
      playing: !v.paused && !v.ended && v.readyState >= 2,
      currentTime: cur,
      duration: dur,
      vu: readVU(v),
      dsp: dspWired
    });
  }, 120);
})();
"""#
}

private final class DJHostScriptHandler: NSObject, WKScriptMessageHandler {
    weak var target: DJSharedWebHost?
    init(target: DJSharedWebHost) { self.target = target }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        Task { @MainActor in
            self.target?.handleScriptMessage(message.body)
        }
    }
}

// MARK: - Single DJ Deck Engine (Backed by Shared Single-WebView Host so Deck A + Deck B Play Simultaneously!)

@MainActor
final class DJDeckEngine: NSObject, ObservableObject {
    let deckId: DJDeckID
    /// Deck A exposes the active shared host WKWebView; Deck B exposes a tiny inert placeholder
    /// so MainTabView needs ZERO changes while both decks share ONE WebContent audio process!
    let webView: WKWebView
    private unowned let sharedHost: DJSharedWebHost

    @Published var track: VideoTrack? = nil
    @Published var isPlaying: Bool = false
    @Published var isLoading: Bool = false
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var vuLevel: Double = 0
    @Published var webAudioActive: Bool = false
    @Published var waveformBars: [Double] = DJDeckEngine.makeWaveform(seed: "default")

    // Mixer & DSP Parameters
    @Published var deckGain: Double = 1.0
    @Published var eqLowDb: Double = 0.0
    @Published var eqMidDb: Double = 0.0
    @Published var eqHighDb: Double = 0.0
    @Published var filterSweep: Double = 0.0
    @Published var fxEnabled: Bool = false
    @Published var fxX: Double = 0.5
    @Published var fxY: Double = 0.0

    // Tempo & Cue / Loop
    @Published var tempoRate: Double = 1.0
    @Published var keyLock: Bool = true
    @Published var baseBPM: Double = 124.0
    @Published var mainCuePoint: Double = 0.0
    @Published var hotCues: [Double?] = [nil, nil, nil, nil]
    @Published var loopActive: Bool = false
    @Published var loopBeats: Double = 4.0
    @Published var loopStartSec: Double = 0.0
    @Published var loopEndSec: Double = 0.0

    var effectiveBPM: Double { baseBPM * tempoRate }

    var onWillPlay: (() -> Void)?

    private var activeVideoId = ""
    private var crossfadeMultiplier: Double = 1.0
    private var tapTimestamps: [Date] = []

    init(deckId: DJDeckID, sharedHost: DJSharedWebHost) {
        self.deckId = deckId
        self.sharedHost = sharedHost
        if deckId == .a {
            self.webView = sharedHost.webView
        } else {
            let inert = WKWebView(frame: .zero)
            inert.isOpaque = false
            inert.backgroundColor = .clear
            self.webView = inert
        }
        super.init()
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
        mainCuePoint = 0
        hotCues = [nil, nil, nil, nil]
        loopActive = false
        loopStartSec = 0
        loopEndSec = 0
        waveformBars = Self.makeWaveform(seed: newTrack.id)

        let escaped = newTrack.id.replacingOccurrences(of: "'", with: "")
        sharedHost.eval("window.__djHostLoad && window.__djHostLoad('\(deckId.rawValue)', '\(escaped)', \(autoPlay ? "true" : "false"), \(tempoRate), \(keyLock ? "true" : "false"));")
        pushDSP()
    }

    func play() {
        guard track != nil else { return }
        onWillPlay?()
        sharedHost.enableSimultaneousAudioSession()
        isPlaying = true
        sharedHost.eval("window.__djHostCmd && window.__djHostCmd('\(deckId.rawValue)', 'play');")
        pushDSP()
    }

    func pause() {
        isPlaying = false
        vuLevel = 0
        sharedHost.eval("window.__djHostCmd && window.__djHostCmd('\(deckId.rawValue)', 'pause');")
    }

    func togglePlay() {
        if isPlaying { pause() } else { play() }
    }

    func pressMainCue() {
        guard track != nil else { return }
        if isPlaying {
            pause()
            seek(to: mainCuePoint)
        } else {
            if abs(currentTime - mainCuePoint) > 0.35 {
                mainCuePoint = currentTime
            } else {
                seek(to: mainCuePoint)
            }
        }
    }

    func seek(to seconds: Double) {
        guard seconds.isFinite else { return }
        let clamped = duration > 0 ? max(0, min(duration, seconds)) : max(0, seconds)
        currentTime = clamped
        sharedHost.eval("window.__djHostSeek && window.__djHostSeek('\(deckId.rawValue)', \(clamped));")
    }

    func nudge(by delta: Double) {
        seek(to: currentTime + delta)
    }

    func scratch(byDeltaSeconds delta: Double) {
        guard track != nil, delta.isFinite else { return }
        let target = duration > 0 ? max(0, min(duration, currentTime + delta)) : max(0, currentTime + delta)
        currentTime = target
        sharedHost.eval("window.__djHostSeek && window.__djHostSeek('\(deckId.rawValue)', \(target));")
    }

    // MARK: - Hot Cues & Tempo-Synced Beat Loops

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

    func toggleBeatLoop(beats: Double) {
        guard track != nil else { return }
        if loopActive && abs(loopBeats - beats) < 0.05 {
            clearLoop()
        } else {
            loopBeats = beats
            let secPerBeat = 60.0 / max(60.0, effectiveBPM)
            let len = max(0.35, secPerBeat * beats)
            loopStartSec = currentTime
            loopEndSec = duration > 0 ? min(duration, loopStartSec + len) : (loopStartSec + len)
            loopActive = true
            sharedHost.eval("window.__djHostLoop && window.__djHostLoop('\(deckId.rawValue)', true, \(loopStartSec), \(loopEndSec));")
        }
    }

    func clearLoop() {
        loopActive = false
        sharedHost.eval("window.__djHostLoop && window.__djHostLoop('\(deckId.rawValue)', false, 0, 0);")
    }

    // MARK: - BPM Tap & Sync

    func tapBPM() {
        let now = Date()
        if let last = tapTimestamps.last, now.timeIntervalSince(last) > 2.2 {
            tapTimestamps.removeAll()
        }
        tapTimestamps.append(now)
        if tapTimestamps.count > 6 { tapTimestamps.removeFirst() }
        guard tapTimestamps.count >= 2 else { return }
        var total: TimeInterval = 0
        for i in 1..<tapTimestamps.count {
            total += tapTimestamps[i].timeIntervalSince(tapTimestamps[i - 1])
        }
        let avg = total / Double(tapTimestamps.count - 1)
        guard avg > 0.25 && avg < 1.5 else { return }
        let measured = 60.0 / avg
        baseBPM = max(60, min(200, (measured / max(0.5, tempoRate)).rounded()))
    }

    func syncTempo(toTargetBPM targetBPM: Double) {
        guard baseBPM > 40, targetBPM > 40 else { return }
        setTempoRate(max(0.75, min(1.25, targetBPM / baseBPM)))
    }

    // MARK: - DSP Controls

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

    func setFilterSweep(_ val: Double) {
        filterSweep = max(-1.0, min(1.0, val))
        pushDSP()
    }

    func setXYFX(enabled: Bool, x: Double, y: Double) {
        fxEnabled = enabled
        fxX = max(0, min(1, x))
        fxY = max(0, min(1, y))
        pushDSP()
    }

    func resetEQAndFilter() {
        eqLowDb = 0
        eqMidDb = 0
        eqHighDb = 0
        filterSweep = 0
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

    func triggerSamplerPad(_ pad: DJSamplerPad, volume: Double) {
        sharedHost.enableSimultaneousAudioSession()
        let v = max(0.05, min(1.0, volume))
        sharedHost.eval("window.__djSample && window.__djSample('\(pad.jsKey)', \(v));")
    }

    func pushDSP() {
        let finalGain = max(0, min(1, deckGain * crossfadeMultiplier))
        let js = "window.__djHostDSP && window.__djHostDSP('\(deckId.rawValue)', \(finalGain), \(eqLowDb), \(eqMidDb), \(eqHighDb), \(filterSweep), \(fxEnabled ? "true" : "false"), \(fxX), \(fxY), \(tempoRate), \(keyLock ? "true" : "false"));"
        sharedHost.eval(js)
    }

    fileprivate func handleScriptMessage(_ dict: [String: Any]) {
        guard (dict["type"] as? String) == "state" else { return }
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

    static func makeWaveform(seed: String) -> [Double] {
        var h: UInt64 = 5381
        for u in seed.utf8 { h = ((h << 5) &+ h) &+ UInt64(u) }
        var bars: [Double] = []
        bars.reserveCapacity(96)
        for i in 0..<96 {
            h = h &* 6364136223846793005 &+ 1442695040888963407
            let rand = Double((h >> 33) & 0xFFFF) / Double(0xFFFF)
            let pos = Double(i) / 96.0
            let env = 0.45 + 0.45 * sin(pos * .pi) + 0.12 * sin(pos * .pi * 6.0)
            let beatAccent = (i % 4 == 0) ? 0.18 : 0.0
            bars.append(max(0.14, min(1.0, (0.35 + rand * 0.55) * env + beatAccent)))
        }
        return bars
    }
}

// MARK: - 2-Deck DJ Mixer Controller (djay Crossfader + Automix Transitions + Live Sampler)

@MainActor
final class DJMixerController: ObservableObject {
    private let sharedHost: DJSharedWebHost
    let deckA: DJDeckEngine
    let deckB: DJDeckEngine

    @Published var crossfader: Double = 0.0
    @Published var isAutoMixing: Bool = false
    @Published var automixStyle: DJAutomixStyle = .smooth
    @Published var samplerVolume: Double = 0.8

    private var autoMixTask: Task<Void, Never>?

    init(onDeckPlay: @escaping () -> Void) {
        let host = DJSharedWebHost()
        self.sharedHost = host
        let a = DJDeckEngine(deckId: .a, sharedHost: host)
        let b = DJDeckEngine(deckId: .b, sharedHost: host)
        host.deckA = a
        host.deckB = b
        self.deckA = a
        self.deckB = b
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
        let norm = (clamped + 1.0) / 2.0
        deckA.setCrossfadeMultiplier(cos(norm * .pi / 2.0))
        deckB.setCrossfadeMultiplier(sin(norm * .pi / 2.0))
    }

    func triggerSample(_ pad: DJSamplerPad) {
        deckA.triggerSamplerPad(pad, volume: samplerVolume)
    }

    func startAutoCrossfade() {
        if isAutoMixing {
            autoMixTask?.cancel()
            isAutoMixing = false
            return
        }
        let goingToB = crossfader <= 0
        let target: Double = goingToB ? 1.0 : -1.0
        let start = crossfader
        let outDeck = goingToB ? deckA : deckB
        let inDeck = goingToB ? deckB : deckA

        if inDeck.track != nil && !inDeck.isPlaying {
            inDeck.play()
        }

        let style = automixStyle
        if style == .bassSwap {
            inDeck.setEQLow(-18)
        } else if style == .filterSweep {
            inDeck.setFilterSweep(-0.65)
        }

        isAutoMixing = true
        autoMixTask?.cancel()
        autoMixTask = Task { @MainActor [weak self] in
            let steps = 50
            let stepNs: UInt64 = 100_000_000
            for step in 1...steps {
                try? await Task.sleep(nanoseconds: stepNs)
                guard let self, !Task.isCancelled else { return }
                let p = Double(step) / Double(steps)
                self.applyCrossfader(start + (target - start) * p)

                if style == .filterSweep {
                    outDeck.setFilterSweep(p * 0.72)
                    inDeck.setFilterSweep(-(1.0 - p) * 0.65)
                } else if style == .bassSwap {
                    if p >= 0.48 {
                        outDeck.setEQLow(-18)
                        inDeck.setEQLow(0)
                    }
                }
            }
            guard let self else { return }
            outDeck.setFilterSweep(0)
            inDeck.setFilterSweep(0)
            outDeck.setEQLow(0)
            inDeck.setEQLow(0)
            self.isAutoMixing = false
        }
    }

    func pauseBoth() {
        autoMixTask?.cancel()
        isAutoMixing = false
        deckA.pause()
        deckB.pause()
        sharedHost.restoreExclusiveAudioSession()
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
