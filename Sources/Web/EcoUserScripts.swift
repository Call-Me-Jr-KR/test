import Foundation

enum EcoUserScripts {
    static func buildInitScript(
        audioOnly: Bool,
        adBlock: Bool,
        ytDeepPruner: Bool,
        antiAdBlockKiller: Bool,
        trackerShield: Bool,
        annoyanceBlocker: Bool,
        hideShorts: Bool,
        leakDetector: Bool,
        extraHideSelectors: [String],
        otaPatchJS: String,
        volume: Int,
        muted: Bool,
        speed: Double,
        playlistActive: Bool,
        cleanPlayerMode: Bool = false
    ) -> String {
        let a = audioOnly ? "true" : "false"
        let b = adBlock ? "true" : "false"
        let pruner = ytDeepPruner ? "true" : "false"
        let antiAd = antiAdBlockKiller ? "true" : "false"
        let tracker = trackerShield ? "true" : "false"
        let annoy = annoyanceBlocker ? "true" : "false"
        let shorts = hideShorts ? "true" : "false"
        let leak = leakDetector ? "true" : "false"
        let m = muted ? "true" : "false"
        let p = playlistActive ? "true" : "false"
        let cpm = cleanPlayerMode ? "true" : "false"
        let v = max(0, min(100, volume))
        let s = String(format: "%.2f", max(0.5, min(2.0, speed)))

        let selectorsJSON: String = {
            if let data = try? JSONSerialization.data(withJSONObject: extraHideSelectors, options: []),
               let str = String(data: data, encoding: .utf8) {
                return str
            }
            return "[]"
        }()

        return """
        (() => {
          if (window.__ltInstalled) return;
          window.__ltInstalled = true;

          const isTopFrame = (() => {
            try { return window === window.top; } catch { return false; }
          })();
          const isYouTubeHost = () => {
            const h = (location.hostname || '').toLowerCase();
            return h === 'youtube.com' || h.endsWith('.youtube.com');
          };

          // Save original Document.prototype.hidden getter BEFORE spoofing YouTube so our own
          // background auto-resume logic can always read the real visibility state!
          const origHiddenGetter = (() => {
            try {
              const desc = Object.getOwnPropertyDescriptor(Document.prototype, 'hidden');
              return desc && typeof desc.get === 'function' ? desc.get : null;
            } catch { return null; }
          })();
          const realDocHidden = () => {
            try {
              return origHiddenGetter ? !!origHiddenGetter.call(document) : !!document.hidden;
            } catch { return false; }
          };

          // Track real visibility transitions BEFORE spoofing/stopping propagation so we record
          // bgTransitionAt the exact millisecond iOS hides the page (defeats pause-before-didEnterBackground race!).
          let isAppBackgrounded = false;
          let bgTransitionAt = 0;
          let userPaused = false;
          let explicitUserPause = false;
          let hasPlayedOnce = false;
          let trackedPlayUrl = '';

          try {
            const onRealVisibilityOrHide = () => {
              const hiddenNow = realDocHidden();
              if (hiddenNow) {
                isAppBackgrounded = true;
                bgTransitionAt = Date.now();
              }
            };
            document.addEventListener('visibilitychange', onRealVisibilityOrHide, true);
            document.addEventListener('webkitvisibilitychange', onRealVisibilityOrHide, true);
            window.addEventListener('pagehide', () => {
              isAppBackgrounded = true;
              bgTransitionAt = Date.now();
            }, true);
          } catch {}

          // Keep YouTube / YT Music playing in background & lock screen on iOS (scoped ONLY to YouTube!)
          try {
            if (isYouTubeHost()) {
              Object.defineProperty(document, 'hidden', { get: () => false, configurable: true });
              Object.defineProperty(document, 'webkitHidden', { get: () => false, configurable: true });
              Object.defineProperty(document, 'visibilityState', { get: () => 'visible', configurable: true });
              Object.defineProperty(document, 'webkitVisibilityState', { get: () => 'visible', configurable: true });
              const stopVis = (e) => e.stopImmediatePropagation();
              document.addEventListener('visibilitychange', stopVis, true);
              document.addEventListener('webkitvisibilitychange', stopVis, true);
              document.addEventListener('freeze', stopVis, true);
              window.addEventListener('pagehide', stopVis, true);
              window.addEventListener('blur', (e) => {
                e.stopImmediatePropagation();
              }, true);
            }
          } catch {}

          window.__ltConfig = {
            audioOnly: \(a),
            adBlock: \(b),
            ytDeepPruner: \(pruner),
            antiAdBlockKiller: \(antiAd),
            trackerShield: \(tracker),
            annoyanceBlocker: \(annoy),
            hideShorts: \(shorts),
            leakDetector: \(leak),
            extraSelectors: \(selectorsJSON),
            volume: \(v),
            muted: \(m),
            speed: \(s),
            playlistActive: \(p),
            cleanPlayerMode: \(cpm)
          };

          let wasMutedBeforeAd = false;
          let inAd = false;
          let adStartedAt = 0;
          let lastReported = '';
          let lastEndedUrl = '';
          let lastAutoNextUrl = '';
          let lastQualityKey = '';
          let wasAudioOnly = \(a);
          const boundMedia = new WeakSet();
          const reportedLeaks = new Set();
          const reportedMediaUrls = new Set();
          const GENERIC_HTML_TAGS = new Set(['div', 'span', 'iframe', 'section', 'a', 'p', 'article', 'aside', 'header', 'footer', 'main', 'ul', 'li', 'img', 'video', 'audio', 'body', 'html']);

          function postToNative(payload) {
            try {
              if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.litetune) {
                window.webkit.messageHandlers.litetune.postMessage(payload);
              }
            } catch {}
          }

          function sniffMediaUrl(rawUrl) {
            try {
              if (typeof rawUrl !== 'string' || !rawUrl) return;
              let resolved = rawUrl;
              if (!rawUrl.startsWith('http://') && !rawUrl.startsWith('https://')) {
                try { resolved = new URL(rawUrl, location.href).href; } catch { return; }
              }
              if (!resolved.startsWith('http://') && !resolved.startsWith('https://')) return;
              const lower = resolved.toLowerCase();
              // Skip ad domains & YouTube raw MSE range chunks (YouTube pages use native extractor directly)
              if (lower.includes('googlevideo.com') || lower.includes('doubleclick.net') ||
                  lower.includes('googlesyndication') || lower.includes('/pagead/') ||
                  lower.includes('.ts?') || lower.endsWith('.ts') || lower.includes('seg-')) return;

              const cleanPath = lower.split('?')[0].split('#')[0];
              let ext = '';
              let isHLS = false;
              if (cleanPath.endsWith('.mp4') || lower.includes('mime=video%2fmp4') || lower.includes('.mp4?')) {
                ext = 'MP4';
              } else if (cleanPath.endsWith('.m3u8') || lower.includes('.m3u8?')) {
                ext = 'HLS';
                isHLS = true;
              } else if (cleanPath.endsWith('.mp3') || lower.includes('.mp3?')) {
                ext = 'MP3';
              } else if (cleanPath.endsWith('.m4a') || lower.includes('.m4a?')) {
                ext = 'M4A';
              } else if (cleanPath.endsWith('.mov') || lower.includes('.mov?')) {
                ext = 'MOV';
              } else if (cleanPath.endsWith('.webm') || lower.includes('.webm?')) {
                ext = 'WEBM';
              }
              if (!ext) return;

              if (reportedMediaUrls.has(resolved)) return;
              reportedMediaUrls.add(resolved);
              if (reportedMediaUrls.size > 60) {
                const oldest = reportedMediaUrls.values().next().value;
                if (oldest !== undefined) reportedMediaUrls.delete(oldest);
              }

              postToNative({
                type: 'mediaDetected',
                url: resolved,
                ext,
                isHLS,
                title: (document.title || location.hostname || 'Web Video').trim().slice(0, 80),
                pageUrl: location.href || ''
              });
            } catch {}
          }

          function sniffDomMedia() {
            try {
              const nodes = document.querySelectorAll('video, audio, video source, audio source');
              for (const el of nodes) {
                const src = el.currentSrc || el.src || el.getAttribute('src') || '';
                if (src) sniffMediaUrl(src);
              }
            } catch {}
          }

          function reportShield(category, detail, count = 1) {
            postToNative({ type: 'shieldEvent', category, detail, count });
          }

          // Intercept MediaSession ONLY on main-frame YouTube / Clean Player so third-party Browser sites
          // keep their own controls while YouTube cannot override iOS Lock Screen with -10s/+10s skip buttons.
          try {
            if (isTopFrame && (isYouTubeHost() || window.__ltConfig.cleanPlayerMode) &&
                navigator && navigator.mediaSession && typeof navigator.mediaSession.setActionHandler === 'function') {
              const origSetAction = navigator.mediaSession.setActionHandler.bind(navigator.mediaSession);
              const safeSetAction = (act, fn) => {
                try { origSetAction(act, fn); } catch {}
              };
              const pauseAllWebMedia = () => {
                userPaused = true;
                explicitUserPause = true;
                try {
                  const p = document.getElementById('movie_player');
                  if (p && typeof p.pauseVideo === 'function') p.pauseVideo();
                } catch {}
                document.querySelectorAll('audio, video').forEach(m => { try { m.pause(); } catch {} });
              };
              const playAllWebMedia = () => {
                userPaused = false;
                explicitUserPause = false;
                try {
                  const p = document.getElementById('movie_player');
                  if (p && typeof p.playVideo === 'function') p.playVideo();
                } catch {}
                document.querySelectorAll('audio, video').forEach(m => { try { m.play().catch(() => {}); } catch {} });
              };
              const handlePauseAction = () => {
                pauseAllWebMedia();
                postToNative({ type: 'remoteCommand', command: 'pause' });
              };
              const handlePlayAction = () => {
                playAllWebMedia();
                postToNative({ type: 'remoteCommand', command: 'play' });
              };
              const handleNextAction = () => {
                postToNative({ type: 'remoteCommand', command: 'next' });
              };
              const handlePrevAction = () => {
                postToNative({ type: 'remoteCommand', command: 'prev' });
              };

              navigator.mediaSession.setActionHandler = function(action, handler) {
                if (action === 'seekbackward' || action === 'seekforward') {
                  return safeSetAction(action, null);
                }
                if (action === 'nexttrack') return safeSetAction('nexttrack', handleNextAction);
                if (action === 'previoustrack') return safeSetAction('previoustrack', handlePrevAction);
                if (action === 'pause') return safeSetAction('pause', handlePauseAction);
                if (action === 'play') return safeSetAction('play', handlePlayAction);
                return safeSetAction(action, handler);
              };

              safeSetAction('seekbackward', null);
              safeSetAction('seekforward', null);
              safeSetAction('nexttrack', handleNextAction);
              safeSetAction('previoustrack', handlePrevAction);
              safeSetAction('pause', handlePauseAction);
              safeSetAction('play', handlePlayAction);
            }
          } catch {}

          // Detect explicit user clicks on web play/pause controls so we distinguish
          // manual pause from iOS WebKit's automatic background/lock-screen pause.
          document.addEventListener('click', (e) => {
            try {
              const target = e.target;
              if (!target || typeof target.closest !== 'function') return;
              const btn = target.closest(
                '#play-pause-button, .ytp-play-button, .playControl, button[aria-label*="Pause"], button[aria-label*="หยุดชั่วคราว"]'
              );
              if (btn) {
                const media = document.querySelector('audio, video');
                if (media && !media.paused) {
                  userPaused = true;
                  explicitUserPause = true;
                } else if (media && media.paused) {
                  userPaused = false;
                  explicitUserPause = false;
                }
              }
            } catch {}
          }, true);

          // ==================== LAYER 1: DEEP YOUTUBE JSON AD PRUNER ====================
          // Note: Do NOT strip 'endscreen' — YouTube's autonav/up-next handoff depends on it.
          const AD_OBJECT_KEYS = [
            'adPlacements',
            'playerAds',
            'adSlots',
            'adBreakHeartbeatParams',
            'adBreakParams',
            'adSafetyReason'
          ];

          const AD_RENDERER_KEYS = new Set([
            'adSlotRenderer',
            'promotedSparklesWebRenderer',
            'promotedSparklesTextSearchRenderer',
            'promotedVideoRenderer',
            'displayAdRenderer',
            'inFeedAdLayoutRenderer',
            'bannerPromoRenderer',
            'mealbarPromoRenderer',
            'statementBannerRenderer',
            'brandVideoSingletonRenderer',
            'actionCompanionAdRenderer',
            'linearAdSequenceRenderer',
            'instreamVideoAdRenderer',
            'adBreakServiceRenderer',
            'enforcementMessageViewModel'
          ]);

          function textHasAdMarkers(text) {
            if (typeof text !== 'string' || text.length < 20) return false;
            return (
              text.includes('adPlacements') ||
              text.includes('playerAds') ||
              text.includes('adSlots') ||
              text.includes('adBreakParams') ||
              text.includes('adSlotRenderer') ||
              text.includes('promotedSparkles') ||
              text.includes('promotedVideoRenderer') ||
              text.includes('displayAdRenderer') ||
              text.includes('inFeedAdLayoutRenderer') ||
              text.includes('bannerPromoRenderer') ||
              text.includes('mealbarPromoRenderer') ||
              text.includes('statementBannerRenderer') ||
              text.includes('brandVideoSingletonRenderer') ||
              text.includes('actionCompanionAdRenderer') ||
              text.includes('linearAdSequenceRenderer') ||
              text.includes('adBreakServiceRenderer') ||
              text.includes('instreamVideoAdRenderer') ||
              text.includes('enforcementMessageViewModel')
            );
          }

          function pruneYouTubePayload(obj, depth = 0) {
            if (!obj || typeof obj !== 'object' || depth > 12) return 0;
            let stripped = 0;

            if (Array.isArray(obj)) {
              for (let i = obj.length - 1; i >= 0; i--) {
                const item = obj[i];
                if (item && typeof item === 'object') {
                  let isAdItem = false;
                  for (const k of Object.keys(item)) {
                    if (AD_RENDERER_KEYS.has(k)) {
                      isAdItem = true;
                      break;
                    }
                  }
                  if (isAdItem) {
                    obj.splice(i, 1);
                    stripped++;
                    continue;
                  }
                  stripped += pruneYouTubePayload(item, depth + 1);
                }
              }
              return stripped;
            }

            for (const key of AD_OBJECT_KEYS) {
              if (key in obj) {
                if (Array.isArray(obj[key])) {
                  if (obj[key].length > 0) stripped += obj[key].length;
                  obj[key] = [];
                } else if (obj[key]) {
                  delete obj[key];
                  stripped++;
                }
              }
            }

            for (const k of Object.keys(obj)) {
              if (AD_RENDERER_KEYS.has(k)) {
                delete obj[k];
                stripped++;
              } else if (obj[k] && typeof obj[k] === 'object') {
                stripped += pruneYouTubePayload(obj[k], depth + 1);
              }
            }
            return stripped;
          }

          // Hook JSON.parse with fast string pre-check (avoids slow tree walks on non-ad payloads)
          const origJsonParse = JSON.parse;
          JSON.parse = function(text, reviver) {
            const parsed = origJsonParse.call(this, text, reviver);
            try {
              const cfg = window.__ltConfig;
              if (cfg && cfg.adBlock && cfg.ytDeepPruner && parsed && typeof parsed === 'object') {
                const host = location.hostname || '';
                if (host.includes('youtube.com') && textHasAdMarkers(text)) {
                  const n = pruneYouTubePayload(parsed, 0);
                  if (n > 0) reportShield('YT-JSON', 'ตัดโฆษณา YouTube ออกจากสตรีม JSON', n);
                }
              }
            } catch {}
            return parsed;
          };

          const isTrackerHostUrl = (u) => {
            const lower = String(u || '').toLowerCase();
            return (
              lower.includes('/youtubei/v1/log_event') ||
              lower.includes('google-analytics.com') ||
              lower.includes('analytics.google.com') ||
              lower.includes('analytics.tiktok.com') ||
              lower.includes('analytics.spotify.com') ||
              lower.includes('amplitude.com') ||
              lower.includes('mixpanel.com') ||
              lower.includes('segment.io')
            );
          };

          // Hook window.fetch to return instant 200 {} for ad-break checks (prevents player timeout spin!)
          if (typeof window.fetch === 'function') {
            const origFetch = window.fetch;
            window.fetch = async function(input, init) {
              const cfg = window.__ltConfig;
              const url = typeof input === 'string'
                ? input
                : (input instanceof URL ? input.href : (input && input.url ? input.url : ''));
              if (url) sniffMediaUrl(url);
              if (cfg && cfg.adBlock && url) {
                // Return valid empty JSON 200 OK for ad-break / midroll checks so YouTube never stalls waiting on a network error
                if (url.includes('/get_midroll_info') || url.includes('/youtubei/v1/ad_break')) {
                  reportShield('NETWORK', 'สกัดคิวโฆษณาคั่นทันที (0ms)', 1);
                  return new Response('{}', { status: 200, headers: { 'Content-Type': 'application/json; charset=utf-8' } });
                }
                if (url.includes('/pagead/') || url.includes('/api/stats/ads') || url.includes('/ptracking') || url.includes('doubleclick.net')) {
                  reportShield('NETWORK', url.slice(0, 64), 1);
                  return new Response('', { status: 204 });
                }
                if (cfg.trackerShield && isTrackerHostUrl(url)) {
                  reportShield('TRACKER', 'บล็อก Telemetry / Analytics', 1);
                  return new Response('{}', { status: 200, headers: { 'Content-Type': 'application/json; charset=utf-8' } });
                }
              }

              const resp = await origFetch.apply(this, arguments);
              try {
                if (cfg && cfg.adBlock && cfg.ytDeepPruner && url.includes('/youtubei/v1/') &&
                    (url.includes('/player') || url.includes('/next'))) {
                  const cloned = resp.clone();
                  const rawText = await cloned.text();
                  if (textHasAdMarkers(rawText)) {
                    const data = origJsonParse(rawText);
                    const n = pruneYouTubePayload(data, 0);
                    if (n > 0) {
                      reportShield('YT-API', 'สกัดโฆษณาก่อนเล่น (' + url.split('?')[0].split('/').pop() + ')', n);
                      const cleanHeaders = new Headers(resp.headers);
                      cleanHeaders.delete('content-length');
                      cleanHeaders.delete('content-encoding');
                      cleanHeaders.set('content-type', 'application/json; charset=utf-8');
                      return new Response(JSON.stringify(data), {
                        status: resp.status,
                        statusText: resp.statusText,
                        headers: cleanHeaders
                      });
                    }
                  }
                }
              } catch {}
              return resp;
            };
          }

          // Hook XMLHttpRequest for legacy /get_midroll_info & /ad_break calls so they resolve immediately
          if (typeof XMLHttpRequest === 'function') {
            const origXhrOpen = XMLHttpRequest.prototype.open;
            const origXhrSend = XMLHttpRequest.prototype.send;
            XMLHttpRequest.prototype.open = function(method, url) {
              this.__ltUrl = typeof url === 'string' ? url : (url instanceof URL ? url.href : String(url || ''));
              if (this.__ltUrl) sniffMediaUrl(this.__ltUrl);
              return origXhrOpen.apply(this, arguments);
            };
            XMLHttpRequest.prototype.send = function() {
              const cfg = window.__ltConfig;
              const u = this.__ltUrl || '';
              if (cfg && cfg.adBlock && (u.includes('/get_midroll_info') || u.includes('/youtubei/v1/ad_break'))) {
                reportShield('NETWORK', 'สกัด XHR คิวโฆษณาคั่นทันที', 1);
                try {
                  const mockResp = this.responseType === 'json' ? {} : '{}';
                  Object.defineProperty(this, 'readyState', { value: 4, configurable: true });
                  Object.defineProperty(this, 'status', { value: 200, configurable: true });
                  Object.defineProperty(this, 'responseText', { value: '{}', configurable: true });
                  Object.defineProperty(this, 'response', { value: mockResp, configurable: true });
                  setTimeout(() => {
                    try { this.dispatchEvent(new Event('readystatechange')); } catch {}
                    try { this.dispatchEvent(new Event('load')); } catch {}
                  }, 0);
                  return;
                } catch {}
              }
              return origXhrSend.apply(this, arguments);
            };
          }

          // Block tracker beacons (navigator.sendBeacon)
          if (navigator && typeof navigator.sendBeacon === 'function') {
            const origBeacon = navigator.sendBeacon.bind(navigator);
            navigator.sendBeacon = function(url, data) {
              const cfg = window.__ltConfig;
              const u = typeof url === 'string' ? url : (url instanceof URL ? url.href : '');
              if (cfg && cfg.adBlock && cfg.trackerShield && u) {
                if (isTrackerHostUrl(u) || u.includes('/pagead/') || u.includes('doubleclick.net') || u.includes('/ptracking')) {
                  reportShield('TRACKER', 'บล็อก Beacon ติดตามผู้ใช้', 1);
                  return true;
                }
              }
              return origBeacon(url, data);
            };
          }

          // Block ad popups on YouTube and known ad-popup networks (preserve legitimate popups on normal sites)
          if (typeof window.open === 'function') {
            const origOpen = window.open.bind(window);
            const adPopupDomains = ['doubleclick.net', 'googlesyndication', 'popads.', 'popcash.', 'propellerads.', 'exoclick.', 'adsterra.', 'taboola.', 'outbrain.'];
            window.open = function(url, target, features) {
              const cfg = window.__ltConfig;
              const u = String(url || '').toLowerCase();
              const isAuth = u.includes('accounts.google') || u.includes('accounts.spotify') || u.includes('appleid') || u.includes('oauth') || u.includes('login');
              const isAdUrl = adPopupDomains.some(d => u.includes(d));
              if (cfg && cfg.adBlock && cfg.annoyanceBlocker && !isAuth && (isYouTubeHost() || isAdUrl)) {
                reportShield('POPUP', 'บล็อกหน้าต่างป๊อปอัปโฆษณา', 1);
                return null;
              }
              return origOpen(url, target, features);
            };
          }

          // Trap ytInitialPlayerResponse as soon as YouTube sets it
          try {
            let _ytInitResp = window.ytInitialPlayerResponse;
            if (_ytInitResp && window.__ltConfig.adBlock && window.__ltConfig.ytDeepPruner) {
              pruneYouTubePayload(_ytInitResp, 0);
            }
            Object.defineProperty(window, 'ytInitialPlayerResponse', {
              configurable: true,
              get() { return _ytInitResp; },
              set(val) {
                try {
                  if (val && window.__ltConfig.adBlock && window.__ltConfig.ytDeepPruner) {
                    const n = pruneYouTubePayload(val, 0);
                    if (n > 0) reportShield('YT-INIT', 'ลบโฆษณาหน้าวิดีโอตั้งแต่ก่อนโหลด', n);
                  }
                } catch {}
                _ytInitResp = val;
              }
            });
          } catch {}

          // ==================== LAYER 4: COSMETIC & ANNOYANCE CLEANER ====================
          function ensureStyle() {
            const id = 'litetune-eco-style';
            let el = document.getElementById(id);
            const cfg = window.__ltConfig;
            const host = location.hostname || '';
            const isYT = host.includes('youtube.com') && !host.startsWith('music.');
            const isYTM = host.startsWith('music.youtube.com');

            let css = `
              ytm-pivot-bar-renderer,
              ytmusic-pivot-bar-renderer {
                display: none !important;
              }
            `;

            // Auto-hide YouTube's annoying white "Tap to unmute" ("แตะเพื่อเปิดเสียง") box when app isn't muted
            if (!cfg.muted) {
              css += `
                .ytp-unmute,
                button.ytp-unmute,
                .ytp-unmute-inner {
                  display: none !important;
                  opacity: 0 !important;
                  pointer-events: none !important;
                }
              `;
            }

            // Clean Theater / Player-Only Mode (when embedded inside NowPlayingSheetView):
            // Removes YouTube mobile header ("YouTube / Search / เปิดแอป") and duplicate title/metadata below video
            if (cfg.cleanPlayerMode && isYT) {
              css += `
                ytm-mobile-topbar-renderer,
                .mobile-topbar-header,
                #header-bar,
                ytd-masthead,
                #masthead-container,
                ytm-app-promo-banner-renderer,
                .open-in-app-banner,
                ytm-watch-below-the-player,
                .watch-below-the-player,
                ytm-slim-video-metadata-section-renderer,
                ytm-slim-owner-renderer,
                ytm-item-section-renderer,
                ytm-comments-entry-point-header-renderer,
                ytm-engagement-panel-section-list-renderer,
                .related-chips-slot-wrapper,
                #below,
                #secondary,
                #related,
                #comments {
                  display: none !important;
                }
                html, body {
                  background: #000000 !important;
                  margin: 0 !important;
                  padding: 0 !important;
                  overflow: hidden !important;
                  height: 100% !important;
                }
                .player-container,
                #player-container-id,
                #player-container,
                .html5-video-player,
                #movie_player {
                  position: fixed !important;
                  top: 0 !important;
                  left: 0 !important;
                  right: 0 !important;
                  bottom: 0 !important;
                  width: 100vw !important;
                  height: 100vh !important;
                  max-height: 100vh !important;
                  margin: 0 !important;
                  padding: 0 !important;
                  background: #000000 !important;
                  z-index: 9999 !important;
                }
                video.html5-main-video {
                  width: 100vw !important;
                  height: 100vh !important;
                  left: 0 !important;
                  top: 0 !important;
                  object-fit: contain !important;
                }
              `;
            }

            if (cfg.adBlock) {
              css += `
                ytd-ad-slot-renderer,
                ytd-promoted-sparkles-web-renderer,
                ytd-promoted-sparkles-text-search-renderer,
                ytd-display-ad-renderer,
                ytd-in-feed-ad-layout-renderer,
                ytd-banner-promo-renderer,
                ytd-companion-slot-renderer,
                ytd-merch-shelf-renderer,
                ytm-promoted-sparkles-web-renderer,
                ytm-promoted-video-renderer,
                ytm-companion-ad-renderer,
                ytm-companion-slot,
                ytm-in-feed-ad-layout-renderer,
                ytm-ad-slot-renderer,
                ytm-statement-banner-renderer,
                ad-slot-renderer,
                ytmusic-mealbar-promo-renderer,
                ytmusic-statement-banner-renderer,
                .ytp-ad-overlay-container,
                .ytp-ad-module,
                .ytp-ad-player-overlay,
                .ytp-ad-image-overlay,
                .ytp-ad-action-interstitial,
                .ytp-ad-action-interstitial-background-container,
                .ytp-ad-action-interstitial-slot,
                .ytp-paid-content-overlay,
                .ytp-suggested-action,
                .ytp-ce-element,
                .ytp-ce-covering-overlay,
                .ytp-videowall-still,
                #player-ads,
                #masthead-ad,
                .ad-container,
                [class*="sponsored-ad"],
                [id^="google_ads_iframe"],
                ins.adsbygoogle {
                  display: none !important;
                }
              `;

              if (cfg.antiAdBlockKiller) {
                css += `
                  ytd-enforcement-message-view-model,
                  tp-yt-iron-overlay-backdrop,
                  yt-playability-error-supported-renderers {
                    display: none !important;
                  }
                `;
              }

              if (cfg.annoyanceBlocker) {
                css += `
                  #onetrust-consent-sdk,
                  #CybotCookiebotDialog,
                  .cc-window,
                  .fc-consent-root,
                  [id*="cookie-banner"],
                  [class*="cookie-banner"],
                  [class*="consent-modal"],
                  ytd-popup-container tp-yt-paper-dialog:has(ytmusic-mealbar-promo-renderer),
                  ytm-app-promo-banner-renderer,
                  .open-in-app-banner {
                    display: none !important;
                  }
                `;
              }

              if (cfg.hideShorts && (isYT || isYTM)) {
                css += `
                  ytm-reel-shelf-renderer,
                  ytd-reel-shelf-renderer,
                  ytd-rich-shelf-renderer[is-shorts],
                  ytm-pivot-bar-item-renderer:has(.pivot-shorts),
                  a[href^="/shorts"] {
                    display: none !important;
                  }
                `;
              }

              if (Array.isArray(cfg.extraSelectors) && cfg.extraSelectors.length > 0) {
                for (const rawSel of cfg.extraSelectors) {
                  if (typeof rawSel !== 'string') continue;
                  const sel = rawSel.trim();
                  const selLower = sel.toLowerCase();
                  if (!sel || sel === '*' || GENERIC_HTML_TAGS.has(selLower) ||
                      selLower.includes('movie_player') || selLower.includes('html5-main-video') ||
                      selLower.includes('html5-video-player') || /[{}<>\\n\\r;]|\\/\\*/.test(sel)) continue;
                  try { document.querySelector(sel); } catch { continue; }
                  css += `
                    ${sel} {
                      display: none !important;
                    }
                  `;
                }
              }
            }

            if (cfg.audioOnly && (isYT || isYTM)) {
              css += `
                * {
                  backdrop-filter: none !important;
                  -webkit-backdrop-filter: none !important;
                }
              `;
              if (isYT) {
                css += `
                  #cinematics, #comments, #chat, ytm-comments-entry-point-header-renderer {
                    display: none !important;
                  }
                  video.html5-main-video {
                    opacity: 0.001 !important;
                  }
                  .html5-video-player::before {
                    content: "KONG_TUBE • Audio-Only Mode (แตะปุ่ม Video HD ด้านบนเพื่อดูภาพ)";
                    position: absolute;
                    inset: 0;
                    display: flex;
                    align-items: center;
                    justify-content: center;
                    color: #aaaaaa;
                    font-family: -apple-system, sans-serif;
                    font-size: 13px;
                    background: #0f0f0f;
                    pointer-events: none;
                    z-index: 1;
                  }
                `;
              } else if (isYTM) {
                css += `
                  #song-video video, video.html5-main-video {
                    opacity: 0.001 !important;
                  }
                  ytmusic-player-page::before, .background-gradient, canvas {
                    display: none !important;
                  }
                `;
              }
            }

            if (!el) {
              el = document.createElement('style');
              el.id = id;
              (document.head || document.documentElement).appendChild(el);
            }
            if (el.textContent !== css) el.textContent = css;
          }

          function applyAudioAndSpeed() {
            const cfg = window.__ltConfig;
            if (!isYouTubeHost() && !cfg.cleanPlayerMode) return;
            const medias = document.querySelectorAll('audio, video');
            const targetRate = Math.max(0.5, Math.min(2.0, Number(cfg.speed) || 1.0));

            for (const m of medias) {
              try {
                if (!inAd) {
                  m.muted = !!cfg.muted;
                  if (Math.abs((m.playbackRate || 1.0) - targetRate) > 0.01) {
                    m.playbackRate = targetRate;
                  }
                }
                const ratio = Math.max(0, Math.min(1, cfg.volume / 100));
                m.volume = ratio;
              } catch {}
            }
            const player = document.getElementById('movie_player');
            if (player) {
              try {
                if (typeof player.setVolume === 'function') player.setVolume(cfg.volume);
                if (!inAd && typeof player.setPlaybackRate === 'function' && typeof player.getPlaybackRate === 'function') {
                  if (Math.abs((player.getPlaybackRate() || 1.0) - targetRate) > 0.01) {
                    player.setPlaybackRate(targetRate);
                  }
                }
              } catch {}
            }
          }

          function triggerAutoNextIfStuck(endedUrl) {
            if (inAd || window.__ltConfig.playlistActive || userPaused) return;
            const host = location.hostname || '';
            if (!host.includes('youtube.com')) return;
            if (lastAutoNextUrl === endedUrl) return;

            // Give YouTube / YT Music 700ms to advance natively; if still stuck on ended track, click next immediately
            setTimeout(() => {
              try {
                if (inAd || window.__ltConfig.playlistActive || userPaused) return;
                if (location.href !== endedUrl) return;
                const media = document.querySelector('video, audio');
                if (media && !media.ended && !media.paused) return;

                lastAutoNextUrl = endedUrl;
                const nextSelectors = host.startsWith('music.youtube.com')
                  ? ['.next-button', 'tp-yt-paper-icon-button.next-button']
                  : ['.ytp-autonav-endscreen-upnext-play-button', '.ytp-upnext-autoplay-icon', '.ytp-next-button'];
                for (const sel of nextSelectors) {
                  const btn = document.querySelector(sel);
                  if (btn) {
                    btn.click();
                    return;
                  }
                }
              } catch {}
            }, 700);
          }

          function notifyTrackEnded() {
            if (inAd) return;
            const url = location.href;
            if (url === lastEndedUrl) return;
            lastEndedUrl = url;
            postToNative({ type: 'trackEnded', url });
            // In Clean Player mode, NativePlayerController owns the Up-Next queue; don't fight it with DOM next click.
            if (!window.__ltConfig.cleanPlayerMode) {
              triggerAutoNextIfStuck(url);
            }
          }

          function resumeMediaIfBackgroundInterrupted(m) {
            if (!m || userPaused || explicitUserPause || inAd || m.ended) return;
            // Ignore YouTube's internal initial-load pause events BEFORE playback actually starts,
            // otherwise userPaused gets poisoned to true and blocks kickstart autoplay!
            if (!hasPlayedOnce && (Number(m.currentTime) || 0) < 0.25) {
              return;
            }
            const actuallyHidden = isAppBackgrounded || realDocHidden();
            const inBgTransitionWindow = bgTransitionAt > 0 && (Date.now() - bgTransitionAt) < 3000;
            // When the page is genuinely hidden (screen locked / swiped to Home) and the user did NOT
            // tap Pause via Lock Screen / Control Center / web button, iOS WebKit is pausing the video
            // element on background transition -> ALWAYS auto-resume instead of poisoning userPaused!
            if (!actuallyHidden && !inBgTransitionWindow) {
              userPaused = true;
              return;
            }
            for (const delay of [80, 350]) {
              setTimeout(() => {
                try {
                  if (!userPaused && !explicitUserPause && !inAd && m.paused && !m.ended) {
                    m.play().catch(() => {});
                  }
                } catch {}
              }, delay);
            }
          }

          function bindMediaEvents() {
            if (!isTopFrame) return;
            if (!isYouTubeHost() && !window.__ltConfig.cleanPlayerMode) return;
            if (location.href !== trackedPlayUrl) {
              trackedPlayUrl = location.href;
              hasPlayedOnce = false;
            }
            const medias = document.querySelectorAll('audio, video');
            for (const m of medias) {
              if (!boundMedia.has(m)) {
                boundMedia.add(m);
                m.addEventListener('ended', notifyTrackEnded);
                m.addEventListener('playing', () => {
                  hasPlayedOnce = true;
                  trackedPlayUrl = location.href;
                  userPaused = false;
                  explicitUserPause = false;
                  if (location.href !== lastEndedUrl) {
                    lastEndedUrl = '';
                    lastAutoNextUrl = '';
                  }
                });
                m.addEventListener('pause', () => {
                  resumeMediaIfBackgroundInterrupted(m);
                });
                // Auto-start freshly loaded track in Clean Player (foreground) AND locked/backgrounded transitions
                const autoStartFreshTrack = () => {
                  const isFreshTrack = (Number(m.currentTime) || 0) < 2.0;
                  const hidden = isAppBackgrounded || realDocHidden();
                  const shouldAutoStart = hidden || !!window.__ltConfig.cleanPlayerMode;
                  if (isFreshTrack && shouldAutoStart && !userPaused && !inAd && m.paused && !m.ended) {
                    try { m.muted = !!window.__ltConfig.muted; } catch {}
                    m.play().catch(() => {});
                  }
                };
                m.addEventListener('canplay', autoStartFreshTrack);
                m.addEventListener('loadeddata', autoStartFreshTrack);
                m.addEventListener('loadedmetadata', autoStartFreshTrack);
              }
              if ((window.__ltConfig.playlistActive || window.__ltConfig.cleanPlayerMode) && !inAd && Number.isFinite(m.duration) && m.duration > 10) {
                if (m.currentTime > 0 && (m.duration - m.currentTime) <= 0.65) {
                  notifyTrackEnded();
                }
              }
            }
          }

          // ==================== LAYER 3: 16X INSTANT AD-SKIP & ANTI-ADBLOCK KILLER ====================
          function optimizeYouTube() {
            const cfg = window.__ltConfig;
            const host = location.hostname || '';
            if (!host.includes('youtube.com')) return;

            const isYTM = host.startsWith('music.youtube.com');
            const player = document.getElementById('movie_player');
            const video = document.querySelector('video');

            // Apply low-bandwidth quality ONCE per video on youtube.com (NEVER hammer every 450ms and NEVER force on YT Music!)
            if (!isYTM && player && typeof player.getPlaybackQuality === 'function') {
              try {
                const trackKey = location.pathname + location.search;
                if (cfg.audioOnly) {
                  if (lastQualityKey !== trackKey && video && video.readyState >= 2) {
                    const levels = typeof player.getAvailableQualityLevels === 'function'
                      ? (player.getAvailableQualityLevels() || []).filter(l => l && l !== 'auto')
                      : [];
                    const lowest = levels.length > 0 ? levels[levels.length - 1] : 'tiny';
                    const q = player.getPlaybackQuality();
                    if (q && q !== lowest && q !== 'unknown') {
                      if (typeof player.setPlaybackQualityRange === 'function') {
                        player.setPlaybackQualityRange(lowest, lowest);
                      }
                      if (typeof player.setPlaybackQuality === 'function') {
                        player.setPlaybackQuality(lowest);
                      }
                    }
                    lastQualityKey = trackKey;
                  }
                } else if (wasAudioOnly && !cfg.audioOnly) {
                  lastQualityKey = '';
                  if (typeof player.setPlaybackQualityRange === 'function') {
                    player.setPlaybackQualityRange('small', 'hd1080');
                  }
                  if (typeof player.setPlaybackQuality === 'function') {
                    player.setPlaybackQuality('default');
                  }
                  if (video) video.style.removeProperty('opacity');
                }
              } catch {}
            }
            wasAudioOnly = cfg.audioOnly;

            if (cfg.adBlock && player) {
              const adShowing = player.classList.contains('ad-showing') || player.classList.contains('ad-interrupting');
              if (adShowing && video) {
                if (!inAd) {
                  wasMutedBeforeAd = video.muted;
                  inAd = true;
                  adStartedAt = Date.now();
                  reportShield('AD-SKIP', 'ข้ามโฆษณาวิดีโอ YouTube ทันที', 1);
                } else if (cfg.leakDetector && adStartedAt > 0 && (Date.now() - adStartedAt) > 1800) {
                  reportAdLeak('VIDEO-LEAK', '.' + Array.from(player.classList).slice(0, 3).join('.'), '', 'Video ad lingered >1.8s: ' + document.title);
                  adStartedAt = 0;
                }
                video.muted = true;
                try { video.playbackRate = 16; } catch {}
                if (Number.isFinite(video.duration) && video.duration > 0) {
                  try { video.currentTime = video.duration; } catch {}
                }
                const skipBtns = document.querySelectorAll('.ytp-skip-ad-button, .ytp-ad-skip-button, .ytp-ad-skip-button-modern, .ytp-ad-overlay-close-button, .ytp-ad-action-interstitial-slot button');
                skipBtns.forEach(btn => { try { btn.click(); } catch {} });
              } else if (inAd) {
                if (video) {
                  video.muted = window.__ltConfig.muted || wasMutedBeforeAd;
                  try { video.playbackRate = Number(cfg.speed) || 1.0; } catch {}
                }
                inAd = false;
                adStartedAt = 0;
              }

              // Kill post-roll static "Visit Advertiser" interstitial screen immediately
              const interstitial = document.querySelector('.ytp-ad-action-interstitial');
              if (interstitial) {
                interstitial.remove();
                reportShield('POST-AD', 'ลบหน้าโฆษณาหลังจบวิดีโอทันที', 1);
              }
            }

            // Auto-dismiss YouTube mobile's "Tap to unmute" ("แตะเพื่อเปิดเสียง") button ONLY inside main watch player
            if (!cfg.muted && !inAd && (location.pathname.startsWith('/watch') || cfg.cleanPlayerMode)) {
              const unmuteBtn = document.querySelector(
                '#movie_player .ytp-unmute, #movie_player button.ytp-unmute, .html5-video-player .ytp-unmute'
              );
              if (unmuteBtn) {
                try { unmuteBtn.click(); } catch {}
                if (video) {
                  try {
                    video.muted = false;
                    if (video.paused && !userPaused) video.play().catch(() => {});
                  } catch {}
                }
              } else if (video && video.muted && cfg.cleanPlayerMode) {
                try { video.muted = false; } catch {}
              }
            }

            // Skip YouTube's 10-second Up-Next autoplay countdown immediately when a video ends
            if (!inAd && !cfg.playlistActive && !userPaused) {
              const upNextBtn = document.querySelector('.ytp-autonav-endscreen-upnext-play-button, .ytp-upnext-autoplay-icon');
              if (upNextBtn && upNextBtn.offsetParent !== null) {
                try { upNextBtn.click(); } catch {}
              }
            }

            // Anti-AdBlock wall destroyer
            if (cfg.adBlock && cfg.antiAdBlockKiller) {
              const enforcement = document.querySelector('ytd-enforcement-message-view-model');
              if (enforcement) {
                enforcement.remove();
                reportShield('ANTI-WALL', 'ลบหน้าต่างแจ้งเตือนปิด AdBlock', 1);
                if (video && video.paused) video.play().catch(() => {});
              }
            }

            const confirmBtn = document.querySelector('ytmusic-you-there-renderer button, yt-confirm-dialog-renderer #confirm-button button, tp-yt-paper-dialog #confirm-button');
            if (confirmBtn && confirmBtn.offsetParent !== null) {
              confirmBtn.click();
            }
          }

          function reportState() {
            if (!isTopFrame) return;
            const host = location.hostname || '';
            let title = document.title || '';
            let playing = false;
            let progress = 0;
            let duration = 0;
            let currentTime = 0;

            const media = document.querySelector('audio, video');
            if (media) {
              playing = !media.paused && !media.ended;
              if (Number.isFinite(media.duration) && media.duration > 0) {
                duration = media.duration;
                currentTime = Number.isFinite(media.currentTime) ? media.currentTime : 0;
                progress = Math.max(0, Math.min(1, currentTime / duration));
              }
            }

            if (host.startsWith('music.youtube.com')) {
              const t = document.querySelector('ytmusic-player-bar .title')?.textContent?.trim();
              const a = document.querySelector('ytmusic-player-bar .byline')?.textContent?.trim();
              if (t) title = a ? `${t} — ${a}` : t;
            }

            const pctBucket = Math.round(progress * 200);
            const key = `${playing ? '1' : '0'}|${userPaused ? '1' : '0'}|${pctBucket}|${title}`;
            if (key !== lastReported) {
              lastReported = key;
              postToNative({ type: 'nowPlaying', title, playing, progress, duration, currentTime, userPaused });
            }
          }

          window.__ltOnAppBackground = (forceResume) => {
            isAppBackgrounded = true;
            bgTransitionAt = Date.now();
            if (forceResume === true) {
              userPaused = false;
              explicitUserPause = false;
            }
            window.__ltResumeIfInterrupted();
          };

          window.__ltResumeIfInterrupted = () => {
            if (userPaused || explicitUserPause || inAd) return;
            const medias = document.querySelectorAll('audio, video');
            for (const m of medias) {
              try {
                if (m.paused && !m.ended && (m.currentTime > 0 || m.readyState >= 2)) {
                  m.play().catch(() => {});
                }
              } catch {}
            }
          };

          window.__ltOnAppForeground = () => {
            isAppBackgrounded = false;
          };

          window.__ltUpdate = (audioOnly, adBlock) => {
            window.__ltConfig.audioOnly = !!audioOnly;
            window.__ltConfig.adBlock = !!adBlock;
            lastQualityKey = '';
            ensureStyle();
            optimizeYouTube();
          };

          window.__ltUpdateShield = (adBlock, ytDeepPruner, antiAdBlockKiller, trackerShield, annoyanceBlocker, hideShorts) => {
            window.__ltConfig.adBlock = !!adBlock;
            window.__ltConfig.ytDeepPruner = !!ytDeepPruner;
            window.__ltConfig.antiAdBlockKiller = !!antiAdBlockKiller;
            window.__ltConfig.trackerShield = !!trackerShield;
            window.__ltConfig.annoyanceBlocker = !!annoyanceBlocker;
            window.__ltConfig.hideShorts = !!hideShorts;
            ensureStyle();
            optimizeYouTube();
          };

          window.__ltSetVolume = (vol) => {
            window.__ltConfig.volume = Math.max(0, Math.min(100, Number(vol) || 0));
            applyAudioAndSpeed();
          };

          window.__ltSetMuted = (muted) => {
            window.__ltConfig.muted = !!muted;
            ensureStyle();
            applyAudioAndSpeed();
          };

          window.__ltSetCleanPlayerMode = (enabled) => {
            window.__ltConfig.cleanPlayerMode = !!enabled;
            ensureStyle();
          };

          window.__ltSeek = (seconds) => {
            const target = Math.max(0, Number(seconds) || 0);
            const player = document.getElementById('movie_player');
            if (player && typeof player.seekTo === 'function') {
              try {
                player.seekTo(target, true);
              } catch {}
            }
            const medias = document.querySelectorAll('audio, video');
            for (const m of medias) {
              try {
                if (Number.isFinite(m.duration) && m.duration > 0) {
                  m.currentTime = Math.max(0, Math.min(m.duration, target));
                }
              } catch {}
            }
          };

          window.__ltSetSpeed = (rate) => {
            window.__ltConfig.speed = Math.max(0.5, Math.min(2.0, Number(rate) || 1.0));
            applyAudioAndSpeed();
          };

          window.__ltSetPlaylistActive = (active) => {
            window.__ltConfig.playlistActive = !!active;
            lastEndedUrl = '';
            lastAutoNextUrl = '';
          };

          window.__ltTogglePiP = () => {
            const v = document.querySelector('video');
            if (!v) return false;
            try {
              v.style.setProperty('opacity', '1', 'important');
              if (typeof v.webkitSetPresentationMode === 'function') {
                const mode = v.webkitPresentationMode === 'picture-in-picture' ? 'inline' : 'picture-in-picture';
                v.webkitSetPresentationMode(mode);
                return true;
              }
              if (document.pictureInPictureElement) {
                document.exitPictureInPicture().catch(() => {});
                return true;
              }
              if (typeof v.requestPictureInPicture === 'function') {
                v.requestPictureInPicture().catch(() => {});
                return true;
              }
            } catch {}
            return false;
          };

          window.__ltEnterFullscreen = () => {
            const v = document.querySelector('video');
            if (!v) return false;
            try {
              v.style.setProperty('opacity', '1', 'important');
              if (typeof v.webkitEnterFullscreen === 'function') {
                v.webkitEnterFullscreen();
                return true;
              }
              if (typeof v.requestFullscreen === 'function') {
                v.requestFullscreen().catch(() => {});
                return true;
              }
            } catch {}
            return false;
          };

          window.__ltMedia = (cmd) => {
            const host = location.hostname || '';
            const clickFirst = (selectors) => {
              for (const s of selectors) {
                const el = document.querySelector(s);
                if (el) { el.click(); return true; }
              }
              return false;
            };
            if (cmd === 'play') {
              userPaused = false;
              explicitUserPause = false;
              try {
                const p = document.getElementById('movie_player');
                if (p && typeof p.playVideo === 'function') p.playVideo();
              } catch {}
              const medias = document.querySelectorAll('audio, video');
              for (const m of medias) {
                try { if (m.paused) m.play().catch(() => {}); } catch {}
              }
              return;
            }
            if (cmd === 'pause') {
              userPaused = true;
              explicitUserPause = true;
              try {
                const p = document.getElementById('movie_player');
                if (p && typeof p.pauseVideo === 'function') p.pauseVideo();
              } catch {}
              const medias = document.querySelectorAll('audio, video');
              for (const m of medias) {
                try { if (!m.paused) m.pause(); } catch {}
              }
              return;
            }
            if (cmd === 'playpause') {
              const currentMedia = document.querySelector('audio, video');
              if (currentMedia) {
                userPaused = !currentMedia.paused;
                explicitUserPause = userPaused;
              }
              if (host.startsWith('music.youtube.com') && clickFirst(['#play-pause-button'])) return;
              if (host.includes('youtube.com') && clickFirst(['.ytp-play-button', '.icon-button[aria-label*="Pause"]', '.icon-button[aria-label*="Play"]'])) return;
              if (host.includes('soundcloud.com') && clickFirst(['.playControl'])) return;
              if (currentMedia) { if (currentMedia.paused) currentMedia.play().catch(()=>{}); else currentMedia.pause(); }
              return;
            }
            if (cmd === 'next') {
              userPaused = false;
              explicitUserPause = false;
              if (host.startsWith('music.youtube.com') && clickFirst(['.next-button'])) return;
              if (host.includes('youtube.com') && clickFirst(['.ytp-next-button'])) return;
              if (host.includes('soundcloud.com') && clickFirst(['.skipControl__next'])) return;
              if (typeof window.__ltRadioNext === 'function') window.__ltRadioNext();
              return;
            }
            if (cmd === 'prev') {
              userPaused = false;
              explicitUserPause = false;
              if (host.startsWith('music.youtube.com') && clickFirst(['.previous-button'])) return;
              if (host.includes('youtube.com') && clickFirst(['.ytp-prev-button'])) return;
              if (host.includes('soundcloud.com') && clickFirst(['.skipControl__previous'])) return;
              if (typeof window.__ltRadioPrev === 'function') window.__ltRadioPrev();
              return;
            }
          };

          function reportAdLeak(kind, selector, domain, sampleText) {
            if (!isTopFrame || !window.__ltConfig.leakDetector) return;
            const host = location.hostname || '';
            const key = `${kind}|${host}|${selector}|${domain}`;
            if (reportedLeaks.has(key)) return;
            reportedLeaks.add(key);
            if (reportedLeaks.size > 200) {
              const oldest = reportedLeaks.values().next().value;
              if (oldest !== undefined) reportedLeaks.delete(oldest);
            }
            postToNative({
              type: 'adLeak',
              kind,
              pageHost: host,
              pageUrl: location.href || '',
              selector: String(selector || ''),
              domain: String(domain || ''),
              sampleText: String(sampleText || '').slice(0, 140)
            });
          }

          function buildCssSelector(el) {
            if (!el || !el.tagName) return '';
            const tag = el.tagName.toLowerCase();
            if (el.id && /^[a-zA-Z0-9_-]{2,40}$/.test(el.id)) {
              return `${tag}#${el.id}`;
            }
            const classes = Array.from(el.classList || [])
              .filter(c => /^[a-zA-Z0-9_-]{2,40}$/.test(c))
              .slice(0, 2);
            if (classes.length > 0) return `${tag}.${classes.join('.')}`;
            // Only allow bare custom-element tags (e.g. ytm-ad-slot-renderer), NEVER generic tags like div/iframe!
            if (tag.includes('-') && !GENERIC_HTML_TAGS.has(tag)) return tag;
            return '';
          }

          function scanForUnblockedAds() {
            if (!isTopFrame) return;
            const cfg = window.__ltConfig;
            if (!cfg || !cfg.adBlock || !cfg.leakDetector || isAppBackgrounded) return;
            const pageHost = (location.hostname || '').toLowerCase();

            // 1. Scan visible DOM elements that look like unblocked ads / sponsored cards
            try {
              const suspects = document.querySelectorAll(
                'ins.adsbygoogle, iframe[src*="doubleclick"], iframe[src*="googlesyndication"], iframe[src*="adservice"], iframe[src*="adnxs"], iframe[src*="criteo"], iframe[src*="taboola"], iframe[src*="outbrain"], [data-ad-slot], [data-ad-client], ytm-ad-slot-renderer, ytd-ad-slot-renderer, ad-slot-renderer, [class*="sponsored-"], [class*="ad-banner"]'
              );
              for (const el of suspects) {
                const r = el.getBoundingClientRect();
                if (r.width >= 24 && r.height >= 24) {
                  const sel = buildCssSelector(el);
                  if (sel) {
                    const txt = (el.innerText || el.getAttribute('src') || '').trim().replace(/\\s+/g, ' ');
                    reportAdLeak('DOM-AD', sel, '', txt || 'Visible ad container');
                  }
                }
              }

              // Detect visible YouTube/YT Music sponsored badge labels that slipped through (narrow selector!)
              if (pageHost.includes('youtube.com')) {
                const badges = document.querySelectorAll('.badge-shape-wiz__text, ytm-badge-supported-renderer, ytd-badge-supported-renderer');
                let checked = 0;
                for (const b of badges) {
                  if (++checked > 120) break;
                  const txt = (b.textContent || '').trim();
                  if (txt === 'Sponsored' || txt === 'ได้รับการสนับสนุน' || txt === 'Visit advertiser' || txt === 'ไปที่เว็บไซต์ของผู้ลงโฆษณา') {
                    const card = b.closest('ytm-rich-item-renderer, ytm-video-with-context-renderer, ytd-rich-item-renderer, ytd-compact-video-renderer, ytm-item-section-renderer') || b.parentElement;
                    if (card) {
                      const r = card.getBoundingClientRect();
                      if (r.width >= 40 && r.height >= 30) {
                        const sel = buildCssSelector(card);
                        if (sel) {
                          reportAdLeak('SPONSOR-BADGE', sel, '', `${txt}: ${(card.innerText || '').trim().slice(0, 90)}`);
                        }
                      }
                    }
                  }
                }
              }
            } catch {}

            // 2. Scan Performance resource entries for unblocked third-party ad network leaks
            try {
              const entries = performance.getEntriesByType('resource');
              const adHints = ['/pagead/', '/ad_break', 'adservice.', 'adserver.', 'doubleclick.net', 'googlesyndication.com', 'taboola.com', 'outbrain.com', 'popads.', 'criteo.', 'adnxs.', 'get_midroll_info', 'pubads.'];
              for (let i = Math.max(0, entries.length - 40); i < entries.length; i++) {
                const e = entries[i];
                const name = String(e.name || '');
                const lower = name.toLowerCase();
                if (!lower.startsWith('http')) continue;
                if (adHints.some(h => lower.includes(h))) {
                  try {
                    const u = new URL(name);
                    if (u.hostname && u.hostname !== pageHost) {
                      reportAdLeak('NET-LEAK', '', u.hostname, name.slice(0, 120));
                    }
                  } catch {}
                }
              }
            } catch {}
          }

          window.__ltSetExtraSelectors = (arr) => {
            if (Array.isArray(arr)) {
              window.__ltConfig.extraSelectors = arr;
              ensureStyle();
            }
          };

          window.__ltSetLeakDetector = (enabled) => {
            window.__ltConfig.leakDetector = !!enabled;
          };

          if (document.readyState === 'loading') {
            document.addEventListener('DOMContentLoaded', ensureStyle, { once: true });
          } else {
            ensureStyle();
          }

          setInterval(() => {
            if (!document.getElementById('litetune-eco-style')) ensureStyle();
            bindMediaEvents();
            reportState();
            if (isTopFrame) {
              if (!isAppBackgrounded) {
                optimizeYouTube();
                applyAudioAndSpeed();
                sniffDomMedia();
              } else if (window.__ltConfig.adBlock && isYouTubeHost()) {
                // Keep lightweight ad-skip & "Are you still watching?" dismissal running in background
                optimizeYouTube();
              }
            }
          }, 550);

          if (isTopFrame) {
            setInterval(() => {
              scanForUnblockedAds();
            }, 4000);
          }
        })();
        """
    }
}
