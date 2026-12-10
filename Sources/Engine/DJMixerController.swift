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

// MARK: - Single DJ Deck Engine (Algoriddim djay-grade Web Audio DSP: 3-Band EQ + Color Filter LPF/HPF + Echo/Delay XY FX + Sampler + Beat Loops)

@MainActor
final class DJDeckEngine: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    let deckId: DJDeckID
    let webView: WKWebView

    @Published var track: VideoTrack? = nil
    @Published var isPlaying: Bool = false
    @Published var isLoading: Bool = false
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var vuLevel: Double = 0            // 0.0 ... 1.0 live audio level
    @Published var webAudioActive: Bool = false
    @Published var waveformBars: [Double] = DJDeckEngine.makeWaveform(seed: "default")

    // Mixer & DSP Parameters
    @Published var deckGain: Double = 1.0          // 0.0 ... 1.0 vertical channel fader
    @Published var eqLowDb: Double = 0.0           // -18 ... +12 dB (Bass 200Hz)
    @Published var eqMidDb: Double = 0.0           // -18 ... +12 dB (Mid 1000Hz)
    @Published var eqHighDb: Double = 0.0          // -18 ... +12 dB (Treble 3800Hz)
    @Published var filterSweep: Double = 0.0       // -1.0 (LPF) ... 0.0 (OFF) ... +1.0 (HPF)
    @Published var fxEnabled: Bool = false         // XY Echo/Filter FX active
    @Published var fxX: Double = 0.5               // 0.0 ... 1.0 (Delay time / resonance freq)
    @Published var fxY: Double = 0.0               // 0.0 ... 1.0 (Wet mix / feedback)

    // Tempo & Cue / Loop
    @Published var tempoRate: Double = 1.0         // 0.75 ... 1.25 (-25% ... +25%)
    @Published var keyLock: Bool = true            // preservesPitch
    @Published var baseBPM: Double = 124.0
    @Published var mainCuePoint: Double = 0.0      // Classic djay CUE button marker
    @Published var hotCues: [Double?] = [nil, nil, nil, nil]
    @Published var loopActive: Bool = false
    @Published var loopBeats: Double = 4.0
    @Published var loopStartSec: Double = 0.0
    @Published var loopEndSec: Double = 0.0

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

        // Preload blank page so Web Audio Sampler works immediately on Deck A even before loading a track
        if deckId == .a {
            wv.loadHTMLString("<!doctype html><html><body style='background:#000'></body></html>", baseURL: nil)
        }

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
        mainCuePoint = 0
        hotCues = [nil, nil, nil, nil]
        loopActive = false
        loopStartSec = 0
        loopEndSec = 0
        waveformBars = Self.makeWaveform(seed: newTrack.id)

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

    /// Classic djay CUE button behavior:
    /// - While playing -> snap back to mainCuePoint and pause
    /// - While paused at another position -> set new mainCuePoint here
    /// - While paused at mainCuePoint -> seek cleanly to mainCuePoint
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
        webView.evaluateJavaScript("window.__djSeek && window.__djSeek(\(clamped));", completionHandler: nil)
    }

    func nudge(by delta: Double) {
        seek(to: currentTime + delta)
    }

    func scratch(byDeltaSeconds delta: Double) {
        guard track != nil, delta.isFinite else { return }
        let target = duration > 0 ? max(0, min(duration, currentTime + delta)) : max(0, currentTime + delta)
        currentTime = target
        webView.evaluateJavaScript("window.__djSeek && window.__djSeek(\(target));", completionHandler: nil)
    }

    // MARK: - Hot Cues (4 Pads) & Tempo-Synced Beat Loops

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
            webView.evaluateJavaScript("window.__djSetLoop && window.__djSetLoop(true, \(loopStartSec), \(loopEndSec));", completionHandler: nil)
        }
    }

    func clearLoop() {
        loopActive = false
        webView.evaluateJavaScript("window.__djSetLoop && window.__djSetLoop(false, 0, 0);", completionHandler: nil)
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

    // MARK: - DSP Controls (EQ + Color Filter + XY FX + Tempo)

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
        AudioSessionManager.shared.activateSession()
        let v = max(0.05, min(1.0, volume))
        webView.evaluateJavaScript("window.__djSample && window.__djSample('\(pad.jsKey)', \(v));", completionHandler: nil)
    }

    func pushDSP() {
        let finalGain = max(0, min(1, deckGain * crossfadeMultiplier))
        let js = """
        window.__djDSP && window.__djDSP(\(finalGain), \(eqLowDb), \(eqMidDb), \(eqHighDb), \(filterSweep), \(fxEnabled ? "true" : "false"), \(fxX), \(fxY), \(tempoRate), \(keyLock ? "true" : "false"));
        """
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    // MARK: - Deterministic Rich Visual Waveform (100 bars per song)

    static func makeWaveform(seed: String) -> [Double] {
        var h: UInt64 = 5381
        for u in seed.utf8 { h = ((h << 5) &+ h) &+ UInt64(u) }
        var bars: [Double] = []
        bars.reserveCapacity(96)
        for i in 0..<96 {
            h = h &* 6364136223846793005 &+ 1442695040888963407
            let rand = Double((h >> 33) & 0xFFFF) / Double(0xFFFF)
            // Musical envelope (intro -> drop -> verse -> chorus -> outro)
            let pos = Double(i) / 96.0
            let env = 0.45 + 0.45 * sin(pos * .pi) + 0.12 * sin(pos * .pi * 6.0)
            let beatAccent = (i % 4 == 0) ? 0.18 : 0.0
            let val = max(0.14, min(1.0, (0.35 + rand * 0.55) * env + beatAccent))
            bars.append(val)
        }
        return bars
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

    // MARK: - Injected DJ DSP + Web Audio Sampler JS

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
  var dspFilter = 0.0; // -1 LPF ... 0 OFF ... +1 HPF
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

  function post(p) {
    try {
      if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.kongDJ) {
        window.webkit.messageHandlers.kongDJ.postMessage(p);
      }
    } catch (e) {}
  }

  try { if (navigator.audioSession) navigator.audioSession.type = 'playback'; } catch (e) {}

  function getAudioCtx() {
    var AC = window.AudioContext || window.webkitAudioContext;
    if (!AC) return null;
    if (!audioCtx) audioCtx = new AC();
    if (audioCtx.state === 'suspended') {
      try { audioCtx.resume(); } catch (e) {}
    }
    return audioCtx;
  }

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
      var ctx = getAudioCtx();
      if (!ctx) return;
      if (srcNode) { try { srcNode.disconnect(); } catch (e) {} }
      srcNode = ctx.createMediaElementSource(v);
      srcVideo = v;

      lowNode = ctx.createBiquadFilter();
      lowNode.type = 'lowshelf';
      lowNode.frequency.value = 200;

      midNode = ctx.createBiquadFilter();
      midNode.type = 'peaking';
      midNode.frequency.value = 1000;
      midNode.Q.value = 1.0;

      highNode = ctx.createBiquadFilter();
      highNode.type = 'highshelf';
      highNode.frequency.value = 3800;

      colorFilter = ctx.createBiquadFilter();
      colorFilter.type = 'allpass';
      colorFilter.frequency.value = 1000;
      colorFilter.Q.value = 2.8;

      dryGain = ctx.createGain();
      delayNode = ctx.createDelay(1.0);
      delayNode.delayTime.value = 0.25;
      fbGain = ctx.createGain();
      fbGain.gain.value = 0.0;
      wetGain = ctx.createGain();
      wetGain.gain.value = 0.0;

      masterGain = ctx.createGain();
      analyser = ctx.createAnalyser();
      analyser.fftSize = 256;
      vuBuf = new Uint8Array(analyser.frequencyBinCount);

      srcNode.connect(lowNode);
      lowNode.connect(midNode);
      midNode.connect(highNode);
      highNode.connect(colorFilter);

      // Dry path
      colorFilter.connect(dryGain);
      dryGain.connect(masterGain);

      // Echo/Delay Wet FX loop
      colorFilter.connect(delayNode);
      delayNode.connect(fbGain);
      fbGain.connect(delayNode);
      delayNode.connect(wetGain);
      wetGain.connect(masterGain);

      masterGain.connect(analyser);
      analyser.connect(ctx.destination);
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

      // Classic djay Color Filter (LPF < -0.04, OFF, HPF > +0.04)
      try {
        if (dspFilter < -0.04) {
          colorFilter.type = 'lowpass';
          var normL = 1.0 + dspFilter; // 0.0 (deepest bass) .. 0.96 (open)
          var freqL = 180 * Math.pow(80, normL); // 180Hz .. 14.4kHz
          colorFilter.frequency.setTargetAtTime(freqL, t, 0.025);
          colorFilter.Q.setTargetAtTime(3.0, t, 0.025);
        } else if (dspFilter > 0.04) {
          colorFilter.type = 'highpass';
          var freqH = 70 * Math.pow(100, dspFilter); // 70Hz .. 7kHz
          colorFilter.frequency.setTargetAtTime(freqH, t, 0.025);
          colorFilter.Q.setTargetAtTime(3.0, t, 0.025);
        } else {
          colorFilter.type = 'allpass';
        }
      } catch (e) {}

      // XY Echo/Delay FX Pad
      try {
        if (dspFxOn && dspFxY > 0.03) {
          var dTime = 0.08 + dspFxX * 0.48; // 80ms .. 560ms
          delayNode.delayTime.setTargetAtTime(dTime, t, 0.03);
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

  // Built-in Club DJ Web Audio Synthesizer (Zero-latency 8 Sampler Pads!)
  window.__djSample = function(kind, vol) {
    try {
      var ctx = getAudioCtx();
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

  window.__djDSP = function(gain, low, mid, high, flt, fxOn, fxX, fxY, rate, keyLock) {
    dspGain = gain;
    dspLow = low;
    dspMid = mid;
    dspHigh = high;
    dspFilter = flt;
    dspFxOn = !!fxOn;
    dspFxX = fxX;
    dspFxY = fxY;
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
    if (loopOn && loopEnd > loopStart + 0.25 && cur >= loopEnd) {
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
  }, 120);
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

// MARK: - 2-Deck DJ Mixer Controller (djay Crossfader + Automix Transitions + Live Sampler)

@MainActor
final class DJMixerController: ObservableObject {
    let deckA: DJDeckEngine
    let deckB: DJDeckEngine

    /// -1.0 = 100% Deck A, 0.0 = 50/50 Center, +1.0 = 100% Deck B
    @Published var crossfader: Double = 0.0
    @Published var isAutoMixing: Bool = false
    @Published var automixStyle: DJAutomixStyle = .smooth
    @Published var samplerVolume: Double = 0.8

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
        let norm = (clamped + 1.0) / 2.0
        deckA.setCrossfadeMultiplier(cos(norm * .pi / 2.0))
        deckB.setCrossfadeMultiplier(sin(norm * .pi / 2.0))
    }

    func triggerSample(_ pad: DJSamplerPad) {
        // Synthesize directly in Deck A's WebContent AudioContext (same process, zero AVAudioSession clash!)
        deckA.triggerSamplerPad(pad, volume: samplerVolume)
    }

    /// djay-style Automix Transition (Smooth / Filter Sweep / Bass Swap over 5 seconds!)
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
            let stepNs: UInt64 = 100_000_000 // 5.0s club transition
            for step in 1...steps {
                try? await Task.sleep(nanoseconds: stepNs)
                guard let self, !Task.isCancelled else { return }
                let p = Double(step) / Double(steps)
                self.applyCrossfader(start + (target - start) * p)

                if style == .filterSweep {
                    outDeck.setFilterSweep(p * 0.72)         // HPF sweep out
                    inDeck.setFilterSweep(-(1.0 - p) * 0.65) // LPF sweep in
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
