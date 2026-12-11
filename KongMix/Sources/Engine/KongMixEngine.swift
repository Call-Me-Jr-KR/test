import AVFoundation
import Foundation
import SwiftUI
import UIKit
import WebKit

// MARK: - Enums

enum MixDeckID: String, CaseIterable {
    case a = "A"
    case b = "B"
}

enum MixAutomixStyle: String, CaseIterable, Identifiable {
    case smooth = "Smooth"
    case filterSweep = "Filter"
    case bassSwap = "Bass Swap"
    var id: String { rawValue }
}

enum MixFXType: String, CaseIterable, Identifiable {
    case echo = "Echo"
    case filter = "Filter"
    case gate = "Gate"
    var id: String { rawValue }
    var subtitle: String {
        switch self {
        case .echo: return "X: Delay Time • Y: Wet/Feedback"
        case .filter: return "X: Frequency • Y: Resonance"
        case .gate: return "X: Stutter Rate • Y: Depth"
        }
    }
}

enum MixSamplerPad: String, CaseIterable, Identifiable {
    case airhorn = "AIR HORN"
    case laser = "LASER"
    case siren = "SIREN"
    case riser = "RISER"
    case kick = "808 KICK"
    case clap = "CLAP"
    case hihat = "HI-HAT"
    case crash = "CRASH"

    var id: String { rawValue }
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

// MARK: - Extracted Stream Descriptor

struct ExtractedAudioStream {
    let url: URL
    let isHLS: Bool
    let userAgent: String
    let cookieHeader: String
}

// MARK: - Silent Hidden WKWebView Stream Extractor
// Runs Google's real base.js + BotGuard PO Token SILENTLY (always muted, never outputs audio!)
// Captures the signed audio-only .m4a URL (or HLS .m3u8 fallback) and hands it to Native AVAudioEngine / AVPlayer
// so Deck A + Deck B + 8 Sampler Pads play 100% SIMULTANEOUSLY with ZERO audio fighting!

@MainActor
final class KongMixStreamExtractor: NSObject, WKNavigationDelegate, WKUIDelegate {
    let webView: WKWebView

    private var weakHandler: ExtractorScriptProxy?
    private var activeContinuation: CheckedContinuation<ExtractedAudioStream?, Never>?
    private var activeVideoId: String = ""
    private var disableMSEPass: Bool = false
    private var timeoutTask: Task<Void, Never>?
    private var isBusy: Bool = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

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
        let script = WKUserScript(
            source: Self.extractorJS,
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

        let proxy = ExtractorScriptProxy(target: self)
        self.weakHandler = proxy
        ucc.add(proxy, name: "kmExtract")
        wv.navigationDelegate = self
        wv.uiDelegate = self
    }

    func extractStream(videoId: String) async -> ExtractedAudioStream? {
        // Serialize concurrent extractions cleanly
        if isBusy {
            await withCheckedContinuation { cont in
                waiters.append(cont)
            }
        }
        isBusy = true
        defer {
            isBusy = false
            if !waiters.isEmpty {
                let next = waiters.removeFirst()
                next.resume()
            }
        }

        // Pass 1: Normal m.youtube.com -> captures signed audio/mp4 (itag=140) GET videoplayback URL (for full AVAudioEngine DSP!)
        if let first = await runPass(videoId: videoId, forceHLSNoMSE: false, timeoutSec: 4.5) {
            return first
        }
        // Pass 2: Fallback with ManagedMediaSource/MediaSource disabled -> forces Apple HLS .m3u8 / progressive .mp4 on <video>.currentSrc
        return await runPass(videoId: videoId, forceHLSNoMSE: true, timeoutSec: 6.0)
    }

    private func runPass(videoId: String, forceHLSNoMSE: Bool, timeoutSec: Double) async -> ExtractedAudioStream? {
        activeVideoId = videoId
        disableMSEPass = forceHLSNoMSE

        let result: ExtractedAudioStream? = await withCheckedContinuation { cont in
            self.activeContinuation = cont
            let suffix = forceHLSNoMSE ? "&km_nomse=1" : ""
            guard let url = URL(string: "https://m.youtube.com/watch?v=\(videoId)\(suffix)") else {
                self.finishPass(with: nil)
                return
            }
            var req = URLRequest(url: url)
            req.setValue("https://m.youtube.com/", forHTTPHeaderField: "Referer")
            self.webView.load(req)

            self.timeoutTask?.cancel()
            self.timeoutTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeoutSec * 1_000_000_000))
                guard let self, !Task.isCancelled else { return }
                self.finishPass(with: nil)
            }
        }

        // Immediately stop silent extractor page so it uses 0 CPU and 0 audio!
        webView.stopLoading()
        webView.loadHTMLString("<html><body style='background:#000'></body></html>", baseURL: nil)
        return result
    }

    private func finishPass(with stream: ExtractedAudioStream?) {
        timeoutTask?.cancel()
        timeoutTask = nil
        guard let cont = activeContinuation else { return }
        activeContinuation = nil
        cont.resume(returning: stream)
    }

    fileprivate func handleExtractedMessage(_ body: Any) {
        guard activeContinuation != nil,
              let dict = body as? [String: Any],
              let rawUrl = dict["url"] as? String,
              let url = URL(string: rawUrl) else { return }

        let isHLS = (dict["isHLS"] as? Bool) ?? rawUrl.contains(".m3u8") || rawUrl.contains("manifest.googlevideo.com")
        let cleaned = isHLS ? url : Self.stripRangeParams(from: url)

        Task { @MainActor [weak self] in
            guard let self, self.activeContinuation != nil else { return }
            let cookieHeader = await self.collectCookiesHeader()
            self.finishPass(with: ExtractedAudioStream(
                url: cleaned,
                isHLS: isHLS,
                userAgent: Self.mobileSafariUA,
                cookieHeader: cookieHeader
            ))
        }
    }

    private func collectCookiesHeader() async -> String {
        await withCheckedContinuation { cont in
            WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cookies in
                var map: [String: String] = [:]
                for c in cookies {
                    let dom = c.domain.lowercased()
                    if (dom.contains("youtube.com") || dom.contains("googlevideo.com")) && !c.value.isEmpty {
                        map[c.name] = c.value
                    }
                }
                cont.resume(returning: map.map { "\($0.key)=\($0.value)" }.joined(separator: "; "))
            }
        }
    }

    private static func stripRangeParams(from url: URL) -> URL {
        guard var comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let items = comps.queryItems else { return url }
        let drop: Set<String> = ["range", "rn", "rbuf", "ump", "srfvp"]
        comps.queryItems = items.filter { !drop.contains($0.name.lowercased()) }
        return comps.url ?? url
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {}
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {}

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        nil
    }

    private static let extractorJS = #"""
(function() {
  if (window.__kmExtractorInstalled) return;
  window.__kmExtractorInstalled = true;

  var sent = false;
  var noMSE = (location.href.indexOf('km_nomse=1') !== -1);

  function report(url, isHLS) {
    if (sent || !url || typeof url !== 'string') return;
    if (url.indexOf('http') !== 0) return;
    sent = true;
    try {
      var v = document.querySelector('video');
      if (v) { v.muted = true; v.pause(); }
    } catch (e) {}
    try {
      if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.kmExtract) {
        window.webkit.messageHandlers.kmExtract.postMessage({ url: url, isHLS: !!isHLS });
      }
    } catch (e) {}
  }

  // On Pass 2 (km_nomse=1), disable ManagedMediaSource/MediaSource so YouTube gives direct Apple HLS .m3u8 / MP4!
  if (noMSE) {
    try { Object.defineProperty(window, 'ManagedMediaSource', { get: function() { return undefined; }, configurable: true }); } catch (e) {}
    try { Object.defineProperty(window, 'MediaSource', { get: function() { return undefined; }, configurable: true }); } catch (e) {}
  }

  function inspectURL(url, method) {
    if (sent || !url || typeof url !== 'string') return;
    var m = (method || 'GET').toUpperCase();
    if (url.indexOf('manifest.googlevideo.com') !== -1 || url.indexOf('.m3u8') !== -1) {
      report(url, true);
      return;
    }
    if (m === 'GET' && url.indexOf('googlevideo.com/videoplayback') !== -1) {
      var low = url.toLowerCase();
      // Prefer audio/mp4 (itag=140 / mime=audio%2Fmp4) for native AVAudioFile/AVAudioEngine!
      if (low.indexOf('mime=audio%2fmp4') !== -1 || low.indexOf('mime=audio/mp4') !== -1 || low.indexOf('itag=140') !== -1) {
        report(url, false);
        return;
      }
      if (noMSE && (low.indexOf('mime=video%2fmp4') !== -1 || low.indexOf('itag=18') !== -1)) {
        report(url, false);
        return;
      }
    }
  }

  // Hook fetch
  try {
    var origFetch = window.fetch;
    if (origFetch) {
      window.fetch = function(input, init) {
        var url = (typeof input === 'string') ? input : (input && input.url ? input.url : '');
        var method = (init && init.method) ? init.method : (input && input.method ? input.method : 'GET');
        inspectURL(url, method);
        var p = origFetch.apply(this, arguments);
        if (url && url.indexOf('/youtubei/v1/player') !== -1) {
          p.then(function(resp) {
            try {
              resp.clone().json().then(function(j) {
                if (j && j.streamingData && j.streamingData.hlsManifestUrl && noMSE) {
                  report(j.streamingData.hlsManifestUrl, true);
                }
              }).catch(function() {});
            } catch (e) {}
          }).catch(function() {});
        }
        return p;
      };
    }
  } catch (e) {}

  // Hook XHR
  try {
    var origOpen = XMLHttpRequest.prototype.open;
    XMLHttpRequest.prototype.open = function(method, url) {
      inspectURL(url, method);
      return origOpen.apply(this, arguments);
    };
  } catch (e) {}

  // Poll <video> silently (ALWAYS muted!) to trigger base.js stream fetch & capture direct src/HLS
  var tries = 0;
  var tm = setInterval(function() {
    tries++;
    if (sent || tries > 40) { clearInterval(tm); return; }
    var v = document.querySelector('video');
    if (v) {
      v.muted = true;
      v.volume = 0;
      v.setAttribute('playsinline', '');
      v.setAttribute('webkit-playsinline', '');
      var s = v.currentSrc || v.src || '';
      if (s && s.indexOf('http') === 0) {
        inspectURL(s, 'GET');
      }
      if (v.paused) {
        try { v.play(); } catch (e) {}
      }
    }
    var mp = document.getElementById('movie_player');
    if (mp && typeof mp.playVideo === 'function') {
      try { mp.mute && mp.mute(); } catch (e) {}
      try { mp.playVideo(); } catch (e) {}
    }
  }, 180);
})();
"""#
}

private final class ExtractorScriptProxy: NSObject, WKScriptMessageHandler {
    weak var target: KongMixStreamExtractor?
    init(target: KongMixStreamExtractor) { self.target = target }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        Task { @MainActor in
            self.target?.handleExtractedMessage(message.body)
        }
    }
}

// MARK: - Native Swift Club Sampler Synthesizer (Zero-Latency PCM Buffers on AVAudioEngine!)

private enum NativeSamplerSynth {
    static let sampleRate: Double = 44100.0

    static func makeBuffer(for pad: MixSamplerPad) -> AVAudioPCMBuffer? {
        let dur: Double
        switch pad {
        case .airhorn: dur = 0.85
        case .laser: dur = 0.42
        case .siren: dur = 1.15
        case .riser: dur = 1.35
        case .kick: dur = 0.38
        case .clap: dur = 0.20
        case .hihat: dur = 0.08
        case .crash: dur = 1.05
        }

        let frameCount = AVAudioFrameCount(sampleRate * dur)
        guard let fmt = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2),
              let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: frameCount) else { return nil }
        buf.frameLength = frameCount
        guard let left = buf.floatChannelData?[0], let right = buf.floatChannelData?[1] else { return nil }

        var phase1 = 0.0, phase2 = 0.0, phase3 = 0.0
        var lpState = 0.0

        for i in 0..<Int(frameCount) {
            let t = Double(i) / sampleRate
            let norm = t / dur
            var s = 0.0

            switch pad {
            case .airhorn:
                let env = t < 0.02 ? (t / 0.02) : (t < 0.62 ? 0.9 : max(0, 1.0 - (t - 0.62) / 0.23))
                let bend = t < 0.05 ? (0.94 + 0.06 * (t / 0.05)) : 1.0
                phase1 += 2 * .pi * 392.0 * bend / sampleRate
                phase2 += 2 * .pi * 493.88 * bend / sampleRate
                phase3 += 2 * .pi * 587.33 * bend / sampleRate
                // Bright sawtooth-like chord
                let w1 = sin(phase1) + 0.5 * sin(2 * phase1) + 0.33 * sin(3 * phase1)
                let w2 = sin(phase2) + 0.5 * sin(2 * phase2) + 0.33 * sin(3 * phase2)
                let w3 = sin(phase3) + 0.5 * sin(2 * phase3) + 0.33 * sin(3 * phase3)
                s = (w1 + w2 + w3) * 0.22 * env

            case .laser:
                let freq = 1950.0 * pow(0.07, norm)
                phase1 += 2 * .pi * freq / sampleRate
                let env = pow(1.0 - norm, 1.4)
                s = (sin(phase1) + 0.45 * sin(2 * phase1)) * 0.48 * env

            case .siren:
                let lfo = 0.5 + 0.5 * sin(2 * .pi * 2.8 * t)
                let freq = 520.0 + 680.0 * lfo
                phase1 += 2 * .pi * freq / sampleRate
                let env = norm > 0.85 ? (1.0 - (norm - 0.85) / 0.15) : 1.0
                s = sin(phase1) * 0.52 * env

            case .riser:
                let noise = Double.random(in: -1...1)
                let alpha = min(0.95, 0.04 + 0.88 * norm * norm)
                lpState += alpha * (noise - lpState)
                let freq = 180.0 * pow(18.0, norm)
                phase1 += 2 * .pi * freq / sampleRate
                let env = (norm < 0.92 ? pow(norm, 1.5) : (1.0 - (norm - 0.92) / 0.08))
                s = (0.55 * (noise - lpState * 0.4) + 0.45 * sin(phase1)) * 0.65 * env

            case .kick:
                let freq = 42.0 + 135.0 * exp(-t * 28.0)
                phase1 += 2 * .pi * freq / sampleRate
                let env = exp(-t * 8.5)
                s = tanh(sin(phase1) * 1.6) * 0.92 * env

            case .clap:
                let burst = (t < 0.012 || (t > 0.018 && t < 0.030) || (t > 0.036 && t < 0.048)) ? 1.0 : exp(-(t - 0.045) * 26.0)
                let noise = Double.random(in: -1...1)
                lpState += 0.25 * (noise - lpState)
                s = (noise - lpState * 0.5) * 0.78 * max(0, burst)

            case .hihat:
                let noise = Double.random(in: -1...1)
                let hp = noise - lpState
                lpState += 0.65 * (noise - lpState)
                s = hp * 0.58 * exp(-t * 48.0)

            case .crash:
                let noise = Double.random(in: -1...1)
                let hp = noise - lpState
                lpState += 0.35 * (noise - lpState)
                s = hp * 0.52 * exp(-t * 3.2)
            }

            let f = Float(max(-0.98, min(0.98, s)))
            left[i] = f
            right[i] = f
        }
        return buf
    }
}

// MARK: - Real-Time PCM Vinyl Scratch Engine (Forward & Reverse Audio Resampler via AVAudioSourceNode!)

private final class VinylScratchUnit {
    private let lock = NSLock()
    private var samplesL: [Float] = []
    private var samplesR: [Float] = []
    private var sampleRate: Double = 44100.0
    private var windowStartSec: Double = 0.0

    private var active: Bool = false
    private var synthFallbackMode: Bool = false
    private var currentFrame: Double = 0.0
    private var targetFrame: Double = 0.0
    private var velocity: Double = 0.0       // frames per output frame (+ forward, - reverse)
    private var freeSpinDecay: Bool = false  // true during BACKSPIN
    private var synthPhase: Double = 0.0

    var isActive: Bool {
        lock.lock(); defer { lock.unlock() }
        return active
    }

    var currentSeconds: Double {
        lock.lock(); defer { lock.unlock() }
        return windowStartSec + (currentFrame / max(1.0, sampleRate))
    }

    func prepareWindow(from file: AVAudioFile, centerSeconds: Double, halfWindowSec: Double = 8.0) -> Bool {
        let sr = file.processingFormat.sampleRate
        guard sr > 0, file.length > 0 else { return false }
        let startSec = max(0, centerSeconds - halfWindowSec)
        let startFrame = AVAudioFramePosition(startSec * sr)
        let maxFrames = AVAudioFramePosition((halfWindowSec * 2.0) * sr)
        let count = Int(min(maxFrames, file.length - startFrame))
        guard count > 1024 else { return false }

        guard let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(count)) else {
            return false
        }
        file.framePosition = startFrame
        do {
            try file.read(into: buf, frameCount: AVAudioFrameCount(count))
        } catch {
            return false
        }
        let n = Int(buf.frameLength)
        guard n > 512, let ch0 = buf.floatChannelData?[0] else { return false }
        let ch1 = (buf.format.channelCount > 1) ? buf.floatChannelData?[1] : ch0

        var arrL = [Float](repeating: 0, count: n)
        var arrR = [Float](repeating: 0, count: n)
        for i in 0..<n {
            arrL[i] = ch0[i]
            arrR[i] = ch1?[i] ?? ch0[i]
        }

        let relFrame = max(0, min(Double(n - 2), (centerSeconds - startSec) * sr))
        lock.lock()
        self.samplesL = arrL
        self.samplesR = arrR
        self.sampleRate = sr
        self.windowStartSec = startSec
        self.currentFrame = relFrame
        self.targetFrame = relFrame
        self.velocity = 0.0
        self.freeSpinDecay = false
        self.synthFallbackMode = false
        self.active = true
        lock.unlock()
        return true
    }

    func startSynthFallback(centerSeconds: Double) {
        lock.lock()
        self.samplesL = []
        self.samplesR = []
        self.windowStartSec = centerSeconds
        self.currentFrame = 0
        self.targetFrame = 0
        self.velocity = 0
        self.freeSpinDecay = false
        self.synthFallbackMode = true
        self.active = true
        lock.unlock()
    }

    func startBackspin(from file: AVAudioFile, atSeconds: Double) -> Bool {
        guard prepareWindow(from: file, centerSeconds: atSeconds, halfWindowSec: 8.0) else { return false }
        lock.lock()
        self.velocity = -4.6 // Fast reverse club backspin!
        self.freeSpinDecay = true
        self.active = true
        lock.unlock()
        return true
    }

    func moveBy(deltaSeconds: Double) {
        lock.lock()
        if synthFallbackMode {
            velocity = max(-4.0, min(4.0, deltaSeconds * 38.0))
        } else {
            let maxF = Double(max(0, samplesL.count - 2))
            targetFrame = max(0, min(maxF, targetFrame + deltaSeconds * sampleRate))
        }
        lock.unlock()
    }

    func stop() -> Double {
        lock.lock()
        let sec = windowStartSec + (currentFrame / max(1.0, sampleRate))
        active = false
        freeSpinDecay = false
        velocity = 0
        lock.unlock()
        return sec
    }

    /// Real-time Core Audio render block (called on audio thread at 44.1kHz)
    func render(frameCount: AVAudioFrameCount, audioBufferList: UnsafeMutablePointer<AudioBufferList>) -> OSStatus {
        let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
        let count = Int(frameCount)

        lock.lock()
        guard active else {
            lock.unlock()
            for buf in abl {
                if let ptr = buf.mData?.assumingMemoryBound(to: Float.self) {
                    ptr.initialize(repeating: 0, count: count)
                }
            }
            return noErr
        }

        let isSynth = synthFallbackMode
        let freeSpin = freeSpinDecay
        let nSamples = samplesL.count

        if isSynth || nSamples < 4 {
            // Subtle velocity-reactive vinyl scratch chirp for HLS streams without local PCM
            var vel = velocity
            var ph = synthPhase
            let outL = abl.count > 0 ? abl[0].mData?.assumingMemoryBound(to: Float.self) : nil
            let outR = abl.count > 1 ? abl[1].mData?.assumingMemoryBound(to: Float.self) : nil
            for i in 0..<count {
                let speed = abs(vel)
                let freq = 260.0 + speed * 520.0
                ph += 2.0 * .pi * freq / 44100.0
                let env = min(0.32, speed * 0.14)
                let sample = Float((sin(ph) * 0.65 + sin(ph * 2.0) * 0.35) * env)
                outL?[i] = sample
                outR?[i] = sample
                vel *= 0.9992
            }
            velocity = vel
            synthPhase = ph.truncatingRemainder(dividingBy: 2.0 * .pi)
            lock.unlock()
            return noErr
        }

        var pos = currentFrame
        var vel = velocity
        let tgt = targetFrame
        let maxF = Double(nSamples - 2)
        let srRatio = sampleRate / 44100.0
        let outL = abl.count > 0 ? abl[0].mData?.assumingMemoryBound(to: Float.self) : nil
        let outR = abl.count > 1 ? abl[1].mData?.assumingMemoryBound(to: Float.self) : nil

        for i in 0..<count {
            if freeSpin {
                pos += vel * srRatio
                vel *= 0.999935 // ~1.1s natural turntable spin-down decay
                if pos <= 0 || abs(vel) < 0.04 {
                    pos = max(0, pos)
                    vel = 0
                    outL?[i] = 0
                    outR?[i] = 0
                    continue
                }
            } else {
                // Smooth spring follower from currentFrame -> targetFrame (authentic turntable inertia!)
                let err = tgt - pos
                let desiredVel = max(-5.5, min(5.5, err * 0.0022))
                vel += (desiredVel - vel) * 0.035
                pos += vel * srRatio
                if pos < 0 { pos = 0; vel = 0 }
                if pos > maxF { pos = maxF; vel = 0 }
            }

            let speed = abs(vel)
            if speed < 0.015 {
                outL?[i] = 0
                outR?[i] = 0
            } else {
                let idx = Int(pos)
                let frac = Float(pos - Double(idx))
                let sL = samplesL[idx] * (1.0 - frac) + samplesL[idx + 1] * frac
                let sR = samplesR[idx] * (1.0 - frac) + samplesR[idx + 1] * frac
                let gain = Float(min(1.0, speed * 3.5))
                outL?[i] = sL * gain
                outR?[i] = sR * gain
            }
        }

        currentFrame = pos
        velocity = vel
        if freeSpin && abs(vel) < 0.04 {
            active = false
            freeSpinDecay = false
        }
        lock.unlock()
        return noErr
    }
}

// MARK: - Crate Pre-Cache Status

enum CrateCacheStatus: Equatable {
    case idle
    case loading
    case readyLocal(URL)
    case readyStream
    case failed
}

// MARK: - Shared Native AVAudioEngine Hub (100% Simultaneous Dual-Deck DSP + Zero Audio Fighting!)

@MainActor
final class KongMixAudioHub {
    let engine = AVAudioEngine()
    let samplerNode = AVAudioPlayerNode()
    let samplerMixer = AVAudioMixerNode()
    private var samplerBuffers: [MixSamplerPad: AVAudioPCMBuffer] = [:]
    private var isStarted = false

    init() {
        engine.attach(samplerNode)
        engine.attach(samplerMixer)
        let stereo = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)
        engine.connect(samplerNode, to: samplerMixer, format: stereo)
        engine.connect(samplerMixer, to: engine.mainMixerNode, format: stereo)
    }

    func ensureRunning() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [])
        try? session.setActive(true)
        if !engine.isRunning {
            engine.prepare()
            try? engine.start()
            isStarted = engine.isRunning
        }
    }

    func playSample(_ pad: MixSamplerPad, volume: Double) {
        ensureRunning()
        samplerMixer.outputVolume = Float(max(0.05, min(1.0, volume)))
        let buf: AVAudioPCMBuffer?
        if let cached = samplerBuffers[pad] {
            buf = cached
        } else {
            let built = NativeSamplerSynth.makeBuffer(for: pad)
            if let built { samplerBuffers[pad] = built }
            buf = built
        }
        guard let pcm = buf else { return }
        if !samplerNode.isPlaying { samplerNode.play() }
        samplerNode.scheduleBuffer(pcm, at: nil, options: [], completionHandler: nil)
    }
}

// MARK: - Single Native DJ Deck (AVAudioEngine Full DSP for .m4a + Native AVPlayer Fallback for HLS!)
// BOTH decks play 100% SIMULTANEOUSLY with ZERO audio fighting!

@MainActor
final class KongMixDeck: ObservableObject {
    let deckId: MixDeckID
    private unowned let hub: KongMixAudioHub
    private unowned let extractor: KongMixStreamExtractor

    // Native AVAudioEngine DSP Nodes (used when .m4a downloads locally -> FULL EQ/Filter/Echo/Limiter/Real Waveform/Real Vinyl Scratch!)
    private let playerNode = AVAudioPlayerNode()
    private let scratchUnit = VinylScratchUnit()
    private var scratchSourceNode: AVAudioSourceNode?
    private let inputMixer = AVAudioMixerNode() // Handles 44.1kHz/48kHz SRC cleanly without disconnecting downstream DSP!
    private let timePitch = AVAudioUnitTimePitch()
    private let eqNode = AVAudioUnitEQ(numberOfBands: 4)
    private let delayNode = AVAudioUnitDelay()
    private let deckMixer = AVAudioMixerNode()
    private var lastPlayerFormat: AVAudioFormat?
    private var audioFile: AVAudioFile?
    private var localTempURL: URL?
    private var fileSampleRate: Double = 44100
    private var fileLengthFrames: AVAudioFramePosition = 0
    private var scheduledStartFrame: AVAudioFramePosition = 0
    private var scheduleToken: Int = 0
    private var isEngineNodesWired = false
    private var wasPlayingBeforeScratch = false
    @Published var isBackspinning: Bool = false

    // Native AVPlayer Fallback (used for HLS .m3u8 streams -> STILL 100% simultaneous with independent Crossfader & Tempo!)
    private var avPlayer: AVPlayer?
    private var avPlayerEndObs: NSObjectProtocol?

    @Published var track: MixTrack? = nil
    @Published var isPlaying: Bool = false
    @Published var isLoading: Bool = false
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var vuLevel: Double = 0
    @Published var webAudioActive: Bool = false // true = Native AVAudioEngine Full EQ/Filter/Echo DSP active!
    @Published var waveformBars: [Double] = KongMixDeck.makeFallbackWaveform(seed: "kongmix")

    @Published var deckGain: Double = 1.0
    @Published var eqLowDb: Double = 0.0
    @Published var eqMidDb: Double = 0.0
    @Published var eqHighDb: Double = 0.0
    @Published var filterSweep: Double = 0.0
    @Published var fxEnabled: Bool = false
    @Published var fxType: MixFXType = .echo
    @Published var fxX: Double = 0.5
    @Published var fxY: Double = 0.0

    @Published var tempoRate: Double = 1.0
    @Published var pitchBendDelta: Double = 0.0
    @Published var keyLock: Bool = true
    @Published var baseBPM: Double = 124.0
    @Published var mainCuePoint: Double = 0.0
    @Published var hotCues: [Double?] = [nil, nil, nil, nil]
    @Published var loopActive: Bool = false
    @Published var loopBeats: Double = 4.0
    @Published var loopStartSec: Double = 0.0
    @Published var loopEndSec: Double = 0.0

    var effectiveBPM: Double { baseBPM * (tempoRate + pitchBendDelta) }

    var onBPMDetected: ((String, Double) -> Void)?
    var onTrackFinished: ((MixDeckID, MixTrack) -> Void)?
    var onStatusMessage: ((String) -> Void)?

    private var crossfadeMultiplier: Double = 1.0
    private var gateMultiplier: Double = 1.0
    private var tapTimestamps: [Date] = []
    private var isCueHolding = false
    private var cueTouchActive = false
    private var isBraking = false
    private var loadTask: Task<Void, Never>?
    private var telemetryTimer: Timer?
    private var gatePhase: Double = 0
    private var lastScratchSeekAt: Date = .distantPast
    private var lastDSPDelayTime: TimeInterval = 0.25
    private var lastFXDispatchAt: Date = .distantPast
    private var liveTapRMS: Double = 0

    init(deckId: MixDeckID, hub: KongMixAudioHub, extractor: KongMixStreamExtractor) {
        self.deckId = deckId
        self.hub = hub
        self.extractor = extractor
        setupEngineChain()
        startTelemetryLoop()
    }

    private func setupEngineChain() {
        let eng = hub.engine
        eng.attach(playerNode)
        eng.attach(inputMixer)
        eng.attach(timePitch)
        eng.attach(eqNode)
        eng.attach(delayNode)
        eng.attach(deckMixer)

        // Configure 4-band EQ: LowShelf 200Hz, Mid Parametric 1000Hz, HighShelf 3800Hz, Color/XY Filter
        eqNode.bands[0].filterType = .lowShelf
        eqNode.bands[0].frequency = 200
        eqNode.bands[0].gain = 0
        eqNode.bands[0].bypass = false

        eqNode.bands[1].filterType = .parametric
        eqNode.bands[1].frequency = 1000
        eqNode.bands[1].bandwidth = 1.0
        eqNode.bands[1].gain = 0
        eqNode.bands[1].bypass = false

        eqNode.bands[2].filterType = .highShelf
        eqNode.bands[2].frequency = 3800
        eqNode.bands[2].gain = 0
        eqNode.bands[2].bypass = false

        eqNode.bands[3].filterType = .lowPass
        eqNode.bands[3].frequency = 18000
        eqNode.bands[3].bypass = true

        delayNode.delayTime = 0.25
        delayNode.feedback = 0
        delayNode.wetDryMix = 0

        let stereo = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
        let unit = self.scratchUnit
        let srcNode = AVAudioSourceNode(format: stereo) { _, _, frameCount, audioBufferList -> OSStatus in
            unit.render(frameCount: frameCount, audioBufferList: audioBufferList)
        }
        self.scratchSourceNode = srcNode
        eng.attach(srcNode)
        eng.connect(srcNode, to: inputMixer, format: stereo)
        eng.connect(playerNode, to: inputMixer, format: stereo)
        eng.connect(inputMixer, to: timePitch, format: stereo)
        eng.connect(timePitch, to: eqNode, format: stereo)
        eng.connect(eqNode, to: delayNode, format: stereo)
        eng.connect(delayNode, to: deckMixer, format: stereo)
        eng.connect(deckMixer, to: eng.mainMixerNode, format: stereo)
        lastPlayerFormat = stereo
        isEngineNodesWired = true

        // Real-time stereo RMS VU meter tap
        deckMixer.installTap(onBus: 0, bufferSize: 1024, format: nil) { [weak self] buffer, _ in
            guard let ch = buffer.floatChannelData?[0] else { return }
            let n = Int(buffer.frameLength)
            guard n > 0 else { return }
            var sum: Float = 0
            let step = max(1, n / 128)
            var count = 0
            var i = 0
            while i < n {
                let s = ch[i]
                sum += s * s
                count += 1
                i += step
            }
            let rms = min(1.0, Double(sqrt(sum / Float(max(1, count)))) * 3.5)
            Task { @MainActor [weak self] in
                self?.liveTapRMS = rms
            }
        }
    }

    // MARK: - Load YouTube Track -> Local Temp .m4a (AVAudioEngine Full DSP) or Native AVPlayer HLS

    func loadTrack(
        _ newTrack: MixTrack,
        rememberedBPM: Double? = nil,
        autoSyncTargetBPM: Double? = nil,
        preCachedFileURL: URL? = nil,
        preCachedStream: ExtractedAudioStream? = nil,
        autoPlay: Bool = false
    ) {
        loadTask?.cancel()
        cleanupPlaybackResources()

        track = newTrack
        isLoading = true
        isPlaying = false
        isBackspinning = false
        currentTime = 0
        duration = 0
        vuLevel = 0
        webAudioActive = false
        mainCuePoint = 0
        hotCues = [nil, nil, nil, nil]
        loopActive = false
        loopStartSec = 0
        loopEndSec = 0
        pitchBendDelta = 0
        waveformBars = Self.makeFallbackWaveform(seed: newTrack.id)

        baseBPM = (rememberedBPM != nil && rememberedBPM! >= 60 && rememberedBPM! <= 200) ? rememberedBPM! : 124.0
        if let target = autoSyncTargetBPM, target > 40 {
            let ratio = target / baseBPM
            tempoRate = (ratio >= 0.75 && ratio <= 1.25) ? ratio : 1.0
        } else {
            tempoRate = 1.0
        }

        // FAST PATH (<0.1s!): If Crate already pre-cached the local .m4a file, load instantly!
        if let preURL = preCachedFileURL, FileManager.default.fileExists(atPath: preURL.path) {
            if prepareAVAudioFile(at: preURL) {
                self.localTempURL = preURL
                self.webAudioActive = true
                self.isLoading = false
                self.applyDSP()
                if autoPlay { self.play() }
                return
            }
        }
        // FAST PATH 2: If Crate already extracted an HLS stream URL, launch Native AVPlayer immediately!
        if let preStream = preCachedStream {
            prepareNativeAVPlayer(stream: preStream, autoPlay: autoPlay)
            return
        }

        let targetId = newTrack.id
        loadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            guard let extracted = await self.extractor.extractStream(videoId: targetId) else {
                guard !Task.isCancelled, self.track?.id == targetId else { return }
                self.isLoading = false
                self.onStatusMessage?("โหลดสตรีม Deck \(self.deckId.rawValue) ไม่สำเร็จ ลองกดเลือกใหม่")
                return
            }
            guard !Task.isCancelled, self.track?.id == targetId else { return }

            if !extracted.isHLS, let fileURL = await Self.downloadStreamToTemp(stream: extracted, prefix: "km_\(self.deckId.rawValue)_\(targetId)") {
                guard !Task.isCancelled, self.track?.id == targetId else {
                    try? FileManager.default.removeItem(at: fileURL)
                    return
                }
                if self.prepareAVAudioFile(at: fileURL) {
                    self.localTempURL = fileURL
                    self.webAudioActive = true
                    self.isLoading = false
                    self.applyDSP()
                    if autoPlay { self.play() }
                    return
                } else {
                    try? FileManager.default.removeItem(at: fileURL)
                }
            }

            guard !Task.isCancelled, self.track?.id == targetId else { return }
            self.prepareNativeAVPlayer(stream: extracted, autoPlay: autoPlay)
        }
    }

    static func downloadStreamToTemp(stream: ExtractedAudioStream, prefix: String) async -> URL? {
        let dest = FileManager.default.temporaryDirectory.appendingPathComponent("\(prefix)_\(UUID().uuidString.prefix(6)).m4a")
        return await Task.detached(priority: .userInitiated) { () -> URL? in
            var req = URLRequest(url: stream.url)
            req.timeoutInterval = 22
            req.httpShouldHandleCookies = false
            req.setValue(stream.userAgent, forHTTPHeaderField: "User-Agent")
            req.setValue("https://m.youtube.com", forHTTPHeaderField: "Origin")
            req.setValue("https://m.youtube.com/", forHTTPHeaderField: "Referer")
            if !stream.cookieHeader.isEmpty {
                req.setValue(stream.cookieHeader, forHTTPHeaderField: "Cookie")
            }
            guard let (tmp, resp) = try? await URLSession.shared.download(for: req),
                  let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return nil
            }
            let size = (try? FileManager.default.attributesOfItem(atPath: tmp.path)[.size] as? Int64) ?? 0
            guard size > 64_000 else { return nil }
            try? FileManager.default.removeItem(at: dest)
            do {
                try FileManager.default.moveItem(at: tmp, to: dest)
                return dest
            } catch {
                return nil
            }
        }.value
    }

    private func prepareAVAudioFile(at url: URL) -> Bool {
        do {
            let file = try AVAudioFile(forReading: url)
            let sr = file.processingFormat.sampleRate
            guard sr > 0, file.length > 0 else { return false }

            // Reconnect ONLY playerNode -> inputMixer if sample rate/channels differ (zero glitch to sibling deck!)
            let eng = hub.engine
            playerNode.stop()
            if lastPlayerFormat != file.processingFormat {
                eng.disconnectNodeOutput(playerNode)
                eng.connect(playerNode, to: inputMixer, format: file.processingFormat)
                lastPlayerFormat = file.processingFormat
            }

            self.audioFile = file
            self.fileSampleRate = sr
            self.fileLengthFrames = file.length
            self.duration = Double(file.length) / sr
            self.currentTime = 0
            self.scheduledStartFrame = 0

            // Extract REAL waveform from actual audio samples in background!
            let targetId = self.track?.id
            Task.detached(priority: .utility) {
                let realBars = Self.analyzeWaveform(fileURL: url, barCount: 140)
                await MainActor.run { [weak self] in
                    guard let self, self.track?.id == targetId, !realBars.isEmpty else { return }
                    self.waveformBars = realBars
                }
            }
            return true
        } catch {
            return false
        }
    }

    private nonisolated static func analyzeWaveform(fileURL: URL, barCount: Int) -> [Double] {
        guard let file = try? AVAudioFile(forReading: fileURL), file.length > 0 else { return [] }
        let total = Int(file.length)
        let strideFrames = max(1, total / barCount)
        let chunkFrames: AVAudioFrameCount = 1024
        guard let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: chunkFrames) else { return [] }
        var peaks: [Double] = []
        peaks.reserveCapacity(barCount)
        for i in 0..<barCount {
            let pos = AVAudioFramePosition(i * strideFrames)
            guard pos < file.length else { break }
            file.framePosition = pos
            let toRead = min(chunkFrames, AVAudioFrameCount(file.length - pos))
            guard toRead > 0 else { break }
            do {
                try file.read(into: buf, frameCount: toRead)
                if let ch = buf.floatChannelData?[0] {
                    var sum: Float = 0
                    let n = Int(buf.frameLength)
                    for j in 0..<n { sum += ch[j] * ch[j] }
                    let rms = Double(sqrt(sum / Float(max(1, n))))
                    peaks.append(rms)
                }
            } catch {
                peaks.append(0.2)
            }
        }
        let maxP = max(0.05, peaks.max() ?? 1.0)
        return peaks.map { max(0.12, min(1.0, $0 / maxP)) }
    }

    private func prepareNativeAVPlayer(stream: ExtractedAudioStream, autoPlay: Bool) {
        hub.ensureRunning()
        var headers: [String: String] = [
            "User-Agent": stream.userAgent,
            "Origin": "https://m.youtube.com",
            "Referer": "https://m.youtube.com/"
        ]
        if !stream.cookieHeader.isEmpty { headers["Cookie"] = stream.cookieHeader }

        let asset = AVURLAsset(url: stream.url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
        let item = AVPlayerItem(asset: asset)
        item.audioTimePitchAlgorithm = keyLock ? .spectral : .varispeed

        let player = AVPlayer(playerItem: item)
        player.automaticallyWaitsToMinimizeStalling = false
        self.avPlayer = player
        self.webAudioActive = false
        self.isLoading = false
        applyDSP()

        if let obs = avPlayerEndObs { NotificationCenter.default.removeObserver(obs) }
        avPlayerEndObs = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let finished = self.track else { return }
                if self.loopActive {
                    self.seek(to: self.loopStartSec)
                    self.play()
                } else {
                    self.isPlaying = false
                    self.vuLevel = 0
                    self.onTrackFinished?(self.deckId, finished)
                }
            }
        }

        if autoPlay { play() }
    }

    private func cleanupPlaybackResources() {
        _ = scratchUnit.stop()
        isBackspinning = false
        scheduleToken += 1
        playerNode.stop()
        audioFile = nil
        if let temp = localTempURL {
            try? FileManager.default.removeItem(at: temp)
            localTempURL = nil
        }
        if let obs = avPlayerEndObs {
            NotificationCenter.default.removeObserver(obs)
            avPlayerEndObs = nil
        }
        avPlayer?.pause()
        avPlayer = nil
    }

    func unloadTrack() {
        loadTask?.cancel()
        cleanupPlaybackResources()
        track = nil
        isPlaying = false
        isLoading = false
        currentTime = 0
        duration = 0
        vuLevel = 0
        webAudioActive = false
        mainCuePoint = 0
        hotCues = [nil, nil, nil, nil]
        loopActive = false
    }

    // MARK: - Transport (100% Simultaneous — NEVER pauses the other deck!)

    func play() {
        guard track != nil else { return }
        if scratchUnit.isActive { _ = scratchUnit.stop() }
        isBackspinning = false
        isBraking = false
        hub.ensureRunning()
        isPlaying = true

        if let file = audioFile {
            scheduleFrom(seconds: currentTime, file: file, autoStart: true)
        } else if let p = avPlayer {
            applyDSP()
            p.rate = Float(max(0.5, min(2.0, tempoRate + pitchBendDelta)))
        }
    }

    func pause() {
        if scratchUnit.isActive { _ = scratchUnit.stop() }
        isBackspinning = false
        isBraking = false
        isPlaying = false
        vuLevel = 0
        if audioFile != nil {
            // Capture exact elapsed position before stopping playerNode
            updateEngineCurrentTime()
            scheduleToken += 1
            playerNode.stop()
        } else {
            avPlayer?.pause()
        }
    }

    func togglePlay() {
        if isPlaying { pause() } else { play() }
    }

    private func scheduleFrom(seconds: Double, file: AVAudioFile, autoStart: Bool) {
        let clampedSec = max(0, min(duration > 0 ? duration - 0.05 : 0, seconds))
        let startFrame = AVAudioFramePosition(clampedSec * fileSampleRate)
        let remaining = max(1, fileLengthFrames - startFrame)

        scheduleToken += 1
        let capturedToken = scheduleToken
        playerNode.stop()
        scheduledStartFrame = startFrame
        currentTime = clampedSec

        playerNode.scheduleSegment(
            file,
            startingFrame: startFrame,
            frameCount: AVAudioFrameCount(remaining),
            at: nil
        ) { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.scheduleToken == capturedToken, self.isPlaying else { return }
                if self.loopActive {
                    self.scheduleFrom(seconds: self.loopStartSec, file: file, autoStart: true)
                } else {
                    self.isPlaying = false
                    self.vuLevel = 0
                    if let finished = self.track {
                        self.onTrackFinished?(self.deckId, finished)
                    }
                }
            }
        }
        applyDSP()
        if autoStart {
            playerNode.play()
        }
    }

    private func updateEngineCurrentTime() {
        guard audioFile != nil,
              playerNode.isPlaying,
              let nodeTime = playerNode.lastRenderTime,
              let playerTime = playerNode.playerTime(forNodeTime: nodeTime) else { return }
        let frame = scheduledStartFrame + playerTime.sampleTime
        let sec = Double(frame) / fileSampleRate
        if sec.isFinite && sec >= 0 {
            currentTime = min(duration, sec)
        }
    }

    func vinylBrake() {
        guard track != nil, isPlaying, !isBraking else { return }
        isBraking = true
        let origRate = tempoRate
        let origKey = keyLock
        keyLock = false
        Task { @MainActor [weak self] in
            let steps = 14
            for step in 1...steps {
                try? await Task.sleep(nanoseconds: 45_000_000)
                guard let self, self.isBraking else { return }
                let ratio = 1.0 - (Double(step) / Double(steps))
                let r = max(0.12, origRate * ratio * ratio)
                if self.audioFile != nil {
                    self.timePitch.rate = Float(r)
                    self.timePitch.pitch = Float(1200.0 * log2(r))
                } else {
                    self.avPlayer?.currentItem?.audioTimePitchAlgorithm = .varispeed
                    self.avPlayer?.rate = Float(r)
                }
            }
            guard let self else { return }
            self.pause()
            self.keyLock = origKey
            self.tempoRate = origRate
            self.applyDSP()
        }
    }

    func cuePressDown() {
        guard track != nil, !cueTouchActive else { return }
        cueTouchActive = true
        if isPlaying {
            pause()
            seek(to: mainCuePoint)
            isCueHolding = false
        } else if abs(currentTime - mainCuePoint) > 0.35 {
            mainCuePoint = currentTime
            isCueHolding = false
        } else {
            isCueHolding = true
            seek(to: mainCuePoint)
            play()
        }
    }

    func cueRelease() {
        cueTouchActive = false
        guard isCueHolding else { return }
        isCueHolding = false
        pause()
        seek(to: mainCuePoint)
    }

    func setPitchBend(_ delta: Double) {
        pitchBendDelta = max(-0.08, min(0.08, delta))
        applyDSP()
    }

    func seek(to seconds: Double) {
        guard seconds.isFinite else { return }
        let clamped = duration > 0 ? max(0, min(duration, seconds)) : max(0, seconds)
        currentTime = clamped
        if let file = audioFile {
            if isPlaying {
                scheduleFrom(seconds: clamped, file: file, autoStart: true)
            } else {
                scheduledStartFrame = AVAudioFramePosition(clamped * fileSampleRate)
            }
        } else if let p = avPlayer {
            let cm = CMTime(seconds: clamped, preferredTimescale: 600)
            p.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero)
        }
    }

    // MARK: - Real-Time PCM Vinyl Scratching & Club Backspin!

    func beginScratch() {
        guard track != nil else { return }
        hub.ensureRunning()
        wasPlayingBeforeScratch = isPlaying
        isBackspinning = false
        if let file = audioFile {
            updateEngineCurrentTime()
            scheduleToken += 1
            playerNode.stop()
            applyDSP()
            _ = scratchUnit.prepareWindow(from: file, centerSeconds: currentTime)
        } else {
            avPlayer?.pause()
            applyDSP()
            scratchUnit.startSynthFallback(centerSeconds: currentTime)
        }
    }

    func updateScratch(deltaSeconds: Double) {
        guard track != nil, deltaSeconds.isFinite else { return }
        if audioFile != nil && scratchUnit.isActive {
            scratchUnit.moveBy(deltaSeconds: deltaSeconds)
            let sec = scratchUnit.currentSeconds
            if sec.isFinite {
                currentTime = duration > 0 ? max(0, min(duration, sec)) : max(0, sec)
            }
        } else {
            scratchUnit.moveBy(deltaSeconds: deltaSeconds)
            scratchThrottled(byDeltaSeconds: deltaSeconds)
        }
    }

    func endScratch() {
        guard track != nil else { return }
        if audioFile != nil {
            let finalSec = scratchUnit.stop()
            let clamped = duration > 0 ? max(0, min(duration, finalSec)) : max(0, finalSec)
            currentTime = clamped
            if wasPlayingBeforeScratch {
                isPlaying = true
                if let file = audioFile {
                    scheduleFrom(seconds: clamped, file: file, autoStart: true)
                }
            } else {
                scheduledStartFrame = AVAudioFramePosition(clamped * fileSampleRate)
            }
        } else {
            _ = scratchUnit.stop()
            flushScratchPosition()
            if wasPlayingBeforeScratch { play() }
        }
    }

    /// Classic DJ Backspin (fast reverse vinyl spin-down from real track audio!)
    func vinylBackspin() {
        guard track != nil else { return }
        hub.ensureRunning()
        if let file = audioFile {
            updateEngineCurrentTime()
            scheduleToken += 1
            playerNode.stop()
            isPlaying = false
            isBackspinning = true
            applyDSP()
            if scratchUnit.startBackspin(from: file, atSeconds: currentTime) {
                Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 1_150_000_000)
                    guard let self else { return }
                    let sec = self.scratchUnit.stop()
                    self.currentTime = self.duration > 0 ? max(0, min(self.duration, sec)) : max(0, sec)
                    self.isBackspinning = false
                    self.vuLevel = 0
                }
            } else {
                isBackspinning = false
            }
        } else {
            vinylBrake()
        }
    }

    func scratchThrottled(byDeltaSeconds delta: Double) {
        guard track != nil, delta.isFinite else { return }
        let target = duration > 0 ? max(0, min(duration, currentTime + delta)) : max(0, currentTime + delta)
        currentTime = target
        let now = Date()
        let interval = (audioFile != nil) ? 0.035 : 0.08
        if now.timeIntervalSince(lastScratchSeekAt) >= interval {
            lastScratchSeekAt = now
            seek(to: target)
        }
    }

    func flushScratchPosition() {
        guard track != nil else { return }
        seek(to: currentTime)
    }

    // MARK: - Hot Cues, Loops & BPM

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
        }
    }

    func clearLoop() { loopActive = false }

    func tapBPM() {
        let now = Date()
        if let last = tapTimestamps.last, now.timeIntervalSince(last) > 2.2 { tapTimestamps.removeAll() }
        tapTimestamps.append(now)
        if tapTimestamps.count > 6 { tapTimestamps.removeFirst() }
        guard tapTimestamps.count >= 2 else { return }
        var total: TimeInterval = 0
        for i in 1..<tapTimestamps.count { total += tapTimestamps[i].timeIntervalSince(tapTimestamps[i - 1]) }
        let avg = total / Double(tapTimestamps.count - 1)
        guard avg > 0.25 && avg < 1.5 else { return }
        let measuredBase = max(60, min(200, ((60.0 / avg) / max(0.5, tempoRate)).rounded()))
        baseBPM = measuredBase
        if let vid = track?.id { onBPMDetected?(vid, measuredBase) }
    }

    func syncTempo(toTargetBPM targetBPM: Double) {
        guard baseBPM > 40, targetBPM > 40 else { return }
        setTempoRate(max(0.75, min(1.25, targetBPM / baseBPM)))
    }

    // MARK: - DSP Parameters

    func setCrossfadeMultiplier(_ mult: Double) { crossfadeMultiplier = max(0, min(1, mult)); applyDSP() }
    func setDeckGain(_ val: Double) { deckGain = max(0, min(1, val)); applyDSP() }
    func setEQLow(_ db: Double) { eqLowDb = max(-18, min(12, db)); applyDSP() }
    func setEQMid(_ db: Double) { eqMidDb = max(-18, min(12, db)); applyDSP() }
    func setEQHigh(_ db: Double) { eqHighDb = max(-18, min(12, db)); applyDSP() }
    func setFilterSweep(_ val: Double) { filterSweep = max(-1.0, min(1.0, val)); applyDSP() }
    func setFXType(_ type: MixFXType) { fxType = type; applyDSP() }
    func setXYFX(enabled: Bool, x: Double, y: Double) {
        let clampedX = max(0, min(1, x))
        let clampedY = max(0, min(1, y))
        let stateChanged = (fxEnabled != enabled)
        fxEnabled = enabled
        fxX = clampedX
        fxY = clampedY
        let now = Date()
        // Throttle continuous drag DSP pushes to ~30Hz (immediate when turning ON/OFF)
        if stateChanged || !enabled || now.timeIntervalSince(lastFXDispatchAt) >= 0.032 {
            lastFXDispatchAt = now
            applyDSP()
        }
    }
    func resetEQAndFilter() { eqLowDb = 0; eqMidDb = 0; eqHighDb = 0; filterSweep = 0; applyDSP() }
    func setTempoRate(_ rate: Double) { tempoRate = max(0.75, min(1.25, rate)); applyDSP() }
    func toggleKeyLock() { keyLock.toggle(); applyDSP() }

    private func applyDSP() {
        let finalVol = Float(max(0, min(1, deckGain * crossfadeMultiplier * gateMultiplier)))
        let finalRate = max(0.5, min(2.0, tempoRate + pitchBendDelta))

        if isEngineNodesWired {
            deckMixer.outputVolume = finalVol
            if !isBraking {
                timePitch.rate = Float(finalRate)
                timePitch.pitch = keyLock ? 0 : Float(1200.0 * log2(finalRate))
            }
            eqNode.bands[0].gain = Float(eqLowDb)
            eqNode.bands[1].gain = Float(eqMidDb)
            eqNode.bands[2].gain = Float(eqHighDb)

            // Color Filter or XY Filter on Band 3 (only change filterType/bypass when actually different!)
            if fxEnabled && fxType == .filter && fxY > 0.03 {
                let wantType: AVAudioUnitEQFilterType = (fxX < 0.5) ? .lowPass : .highPass
                if eqNode.bands[3].filterType != wantType { eqNode.bands[3].filterType = wantType }
                if eqNode.bands[3].bypass { eqNode.bands[3].bypass = false }
                eqNode.bands[3].frequency = Float(140.0 * pow(85.0, fxX))
            } else if filterSweep < -0.04 {
                if eqNode.bands[3].filterType != .lowPass { eqNode.bands[3].filterType = .lowPass }
                if eqNode.bands[3].bypass { eqNode.bands[3].bypass = false }
                let normL = 1.0 + filterSweep
                eqNode.bands[3].frequency = Float(180.0 * pow(80.0, normL))
            } else if filterSweep > 0.04 {
                if eqNode.bands[3].filterType != .highPass { eqNode.bands[3].filterType = .highPass }
                if eqNode.bands[3].bypass { eqNode.bands[3].bypass = false }
                eqNode.bands[3].frequency = Float(70.0 * pow(100.0, filterSweep))
            } else {
                if !eqNode.bands[3].bypass { eqNode.bands[3].bypass = true }
            }

            // XY Echo/Delay FX: Quantize delayTime to 4 musical BPM beat divisions (1/4, 1/2, 3/4, 1 beat)
            // so Core Audio AVAudioUnitDelay NEVER reallocates its ring buffer 60x/sec while dragging!
            if fxEnabled && fxType == .echo && fxY > 0.03 {
                let secPerBeat = 60.0 / max(60.0, effectiveBPM)
                let divisions: [Double] = [0.25, 0.5, 0.75, 1.0]
                let idx = min(divisions.count - 1, max(0, Int(fxX * Double(divisions.count))))
                let targetDelay = max(0.08, min(0.95, secPerBeat * divisions[idx]))
                if abs(targetDelay - lastDSPDelayTime) > 0.015 {
                    lastDSPDelayTime = targetDelay
                    delayNode.delayTime = targetDelay
                }
                delayNode.feedback = Float(min(68.0, fxY * 68.0))
                delayNode.wetDryMix = Float(min(65.0, fxY * 65.0))
            } else {
                if delayNode.wetDryMix > 0 { delayNode.wetDryMix = 0 }
                if delayNode.feedback > 0 { delayNode.feedback = 0 }
            }
        }

        if let p = avPlayer {
            p.volume = finalVol
            p.currentItem?.audioTimePitchAlgorithm = keyLock ? .spectral : .varispeed
            if isPlaying && !isBraking {
                if abs(p.rate - Float(finalRate)) > 0.01 {
                    p.rate = Float(finalRate)
                }
            }
        }
    }

    // MARK: - 30fps Telemetry, Loop Check & Auto-Gate LFO

    private func startTelemetryLoop() {
        telemetryTimer?.invalidate()
        let dt = 1.0 / 30.0
        telemetryTimer = Timer.scheduledTimer(withTimeInterval: dt, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tick(dt: dt)
            }
        }
    }

    private func tick(dt: Double) {
        // Auto-Gate / Stutter FX modulation (works on BOTH AVAudioEngine and AVPlayer!)
        if fxEnabled && fxType == .gate && fxY > 0.03 && isPlaying {
            let hz = 2.0 + fxX * 14.0
            gatePhase += dt * hz
            let squareHigh = (gatePhase.truncatingRemainder(dividingBy: 1.0)) < 0.5
            let nextGate = squareHigh ? 1.0 : max(0.05, 1.0 - fxY * 0.95)
            if abs(nextGate - gateMultiplier) > 0.02 {
                gateMultiplier = nextGate
                applyDSP()
            }
        } else if gateMultiplier < 0.99 {
            gateMultiplier = 1.0
            applyDSP()
        }

        // If real-time PCM vinyl scratch or Backspin is active, sync live time & VU meter!
        if scratchUnit.isActive {
            if audioFile != nil {
                let sec = scratchUnit.currentSeconds
                if sec.isFinite {
                    currentTime = duration > 0 ? max(0, min(duration, sec)) : max(0, sec)
                }
            }
            vuLevel = liveTapRMS
            return
        }

        guard isPlaying else {
            vuLevel = 0
            return
        }

        if audioFile != nil {
            updateEngineCurrentTime()
            vuLevel = liveTapRMS
        } else if let p = avPlayer {
            let cur = p.currentTime().seconds
            if cur.isFinite && cur >= 0 { currentTime = cur }
            if let dur = p.currentItem?.duration.seconds, dur.isFinite && dur > 0 {
                duration = dur
            }
            let vol = deckGain * crossfadeMultiplier * gateMultiplier
            vuLevel = min(1.0, (0.35 + 0.45 * abs(sin(Date().timeIntervalSinceReferenceDate * 9.0))) * vol)
        }

        // Seamless Auto-Loop check
        if loopActive && loopEndSec > loopStartSec + 0.25 && currentTime >= loopEndSec {
            seek(to: loopStartSec)
        }
    }

    static func makeFallbackWaveform(seed: String) -> [Double] {
        var h: UInt64 = 5381
        for u in seed.utf8 { h = ((h << 5) &+ h) &+ UInt64(u) }
        var bars: [Double] = []
        bars.reserveCapacity(140)
        for i in 0..<140 {
            h = h &* 6364136223846793005 &+ 1442695040888963407
            let rand = Double((h >> 33) & 0xFFFF) / Double(0xFFFF)
            let pos = Double(i) / 140.0
            let env = 0.45 + 0.45 * sin(pos * .pi) + 0.12 * sin(pos * .pi * 6.0)
            let beatAccent = (i % 4 == 0) ? 0.22 : 0.0
            bars.append(max(0.14, min(1.0, (0.34 + rand * 0.56) * env + beatAccent)))
        }
        return bars
    }
}

// MARK: - Master Kong MIX Controller

@MainActor
final class KongMixController: ObservableObject {
    let hub = KongMixAudioHub()
    let extractor = KongMixStreamExtractor()
    let deckA: KongMixDeck
    let deckB: KongMixDeck

    /// Exposes hidden silent extractor WKWebView for KongMixWebHostView
    var extractorWebView: WKWebView { extractor.webView }

    @Published var crossfader: Double = 0.0
    @Published var isAutoMixing: Bool = false
    @Published var automixStyle: MixAutomixStyle = .smooth
    @Published var samplerVolume: Double = 0.85
    @Published var toastMessage: String? = nil
    @Published var crateCacheStates: [String: CrateCacheStatus] = [:]

    private var preCachedStreams: [String: ExtractedAudioStream] = [:]
    private var preCacheTasks: [String: Task<Void, Never>] = [:]
    private var autoMixTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?

    init() {
        Self.purgeLeftoverTempAudioFiles()
        let a = KongMixDeck(deckId: .a, hub: hub, extractor: extractor)
        let b = KongMixDeck(deckId: .b, hub: hub, extractor: extractor)
        self.deckA = a
        self.deckB = b
        a.onStatusMessage = { [weak self] msg in self?.showToast(msg) }
        b.onStatusMessage = { [weak self] msg in self?.showToast(msg) }
        applyCrossfader(0.0)
    }

    private static func purgeLeftoverTempAudioFiles() {
        let dir = FileManager.default.temporaryDirectory
        if let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            for f in files where f.lastPathComponent.hasPrefix("km_") && f.pathExtension == "m4a" {
                try? FileManager.default.removeItem(at: f)
            }
        }
    }

    /// Immediately pre-downloads audio (.m4a into tmp/) when a song is added to the Crate!
    /// When loaded onto Deck A/B it launches in <0.1s, and when finished it deletes the temp file automatically.
    func preCacheTrackForCrate(_ track: MixTrack) {
        let vid = track.id
        if let st = crateCacheStates[vid], st == .loading || st == .readyStream { return }
        if case .readyLocal(let u) = crateCacheStates[vid], FileManager.default.fileExists(atPath: u.path) { return }

        crateCacheStates[vid] = .loading
        preCacheTasks[vid]?.cancel()
        preCacheTasks[vid] = Task { @MainActor [weak self] in
            guard let self else { return }
            guard let extracted = await self.extractor.extractStream(videoId: vid) else {
                guard !Task.isCancelled else { return }
                self.crateCacheStates[vid] = .failed
                return
            }
            guard !Task.isCancelled else { return }
            if !extracted.isHLS,
               let fileURL = await KongMixDeck.downloadStreamToTemp(stream: extracted, prefix: "km_crate_\(vid)") {
                guard !Task.isCancelled else {
                    try? FileManager.default.removeItem(at: fileURL)
                    return
                }
                self.crateCacheStates[vid] = .readyLocal(fileURL)
            } else {
                self.preCachedStreams[vid] = extracted
                self.crateCacheStates[vid] = .readyStream
            }
        }
    }

    func removeCrateCache(videoId: String) {
        preCacheTasks[videoId]?.cancel()
        preCacheTasks[videoId] = nil
        preCachedStreams[videoId] = nil
        if case .readyLocal(let u) = crateCacheStates[videoId] {
            // Only remove if not actively owned by Deck A or Deck B
            try? FileManager.default.removeItem(at: u)
        }
        crateCacheStates[videoId] = nil
    }

    func clearAllCrateCaches() {
        for vid in Array(crateCacheStates.keys) {
            removeCrateCache(videoId: vid)
        }
    }

    func wireLibrary(_ library: MixLibraryStore) {
        // Kick off background pre-cache for any saved Crate songs
        for item in library.crateTracks.prefix(6) {
            preCacheTrackForCrate(item)
        }

        let saveBPM: (String, Double) -> Void = { [weak library] vid, bpm in
            library?.saveBPM(bpm, for: vid)
        }
        deckA.onBPMDetected = saveBPM
        deckB.onBPMDetected = saveBPM

        let handleFinished: (MixDeckID, MixTrack) -> Void = { [weak self, weak library] deckId, finished in
            guard let self, let library else { return }
            if library.autoRemoveFinishedFromCrate {
                library.removeFromCrate(videoId: finished.id)
                self.preCachedStreams[finished.id] = nil
                self.crateCacheStates[finished.id] = nil
                let finishedDeck = (deckId == .a) ? self.deckA : self.deckB
                let otherId = (deckId == .a) ? self.deckB.track?.id : self.deckA.track?.id
                if let nextInCrate = library.crateTracks.first(where: { $0.id != otherId }) {
                    self.loadTrack(nextInCrate, into: deckId, library: library)
                    self.showToast("จบเพลงแล้ว — ลบไฟล์ทิ้งและโหลด \"\(nextInCrate.title.prefix(18))\" เข้า Deck \(deckId.rawValue)")
                } else {
                    finishedDeck.unloadTrack()
                    self.showToast("Deck \(deckId.rawValue) จบเพลงแล้ว — ลบไฟล์ชั่วคราวทิ้งเรียบร้อย")
                }
            }
        }
        deckA.onTrackFinished = handleFinished
        deckB.onTrackFinished = handleFinished
    }

    func loadTrack(_ track: MixTrack, into deckId: MixDeckID, library: MixLibraryStore) {
        library.record(track)
        let targetDeck = (deckId == .a) ? deckA : deckB
        let otherDeck = (deckId == .a) ? deckB : deckA
        let remembered = library.rememberedBPM(for: track.id)
        let syncTarget = (library.autoMatchBPM && otherDeck.track != nil) ? otherDeck.effectiveBPM : nil

        var cachedFile: URL? = nil
        if case .readyLocal(let u) = crateCacheStates[track.id], FileManager.default.fileExists(atPath: u.path) {
            // Transfer ownership of pre-cached temp file to the deck (so deck deletes it when finished!)
            cachedFile = u
            crateCacheStates[track.id] = nil
        } else if crateCacheStates[track.id] == .loading {
            // Cancel in-flight background pre-cache so Deck loads with top priority without duplicate extraction
            preCacheTasks[track.id]?.cancel()
            preCacheTasks[track.id] = nil
            crateCacheStates[track.id] = nil
        }
        let cachedStream = preCachedStreams.removeValue(forKey: track.id)

        targetDeck.loadTrack(
            track,
            rememberedBPM: remembered,
            autoSyncTargetBPM: syncTarget,
            preCachedFileURL: cachedFile,
            preCachedStream: cachedStream,
            autoPlay: false
        )
        showToast(cachedFile != nil ? "พร้อมเล่นทันที Deck \(deckId.rawValue): \(track.title.prefix(20))" : "กำลังโหลดเข้า Deck \(deckId.rawValue): \(track.title.prefix(20))")
    }

    func showToast(_ msg: String) {
        toastMessage = msg
        toastTask?.cancel()
        toastTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_400_000_000)
            guard let self, !Task.isCancelled else { return }
            if self.toastMessage == msg { self.toastMessage = nil }
        }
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

    func triggerSample(_ pad: MixSamplerPad) {
        hub.playSample(pad, volume: samplerVolume)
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

        if inDeck.track != nil && !inDeck.isPlaying { inDeck.play() }

        let style = automixStyle
        if style == .bassSwap { inDeck.setEQLow(-18) }
        else if style == .filterSweep { inDeck.setFilterSweep(-0.65) }

        isAutoMixing = true
        autoMixTask?.cancel()
        autoMixTask = Task { @MainActor [weak self] in
            let steps = 50
            for step in 1...steps {
                try? await Task.sleep(nanoseconds: 100_000_000)
                guard let self, !Task.isCancelled else { return }
                let p = Double(step) / Double(steps)
                self.applyCrossfader(start + (target - start) * p)
                if style == .filterSweep {
                    outDeck.setFilterSweep(p * 0.72)
                    inDeck.setFilterSweep(-(1.0 - p) * 0.65)
                } else if style == .bassSwap && p >= 0.48 {
                    outDeck.setEQLow(-18)
                    inDeck.setEQLow(0)
                }
            }
            guard let self else { return }
            outDeck.setFilterSweep(0); inDeck.setFilterSweep(0)
            outDeck.setEQLow(0); inDeck.setEQLow(0)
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

struct KongMixWebHostView: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = .black
        attach(to: container)
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) { attach(to: uiView) }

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
