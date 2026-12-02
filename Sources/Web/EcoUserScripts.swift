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
        playlistActive: Bool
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

          // Keep YouTube / YT Music playing in background & lock screen on iOS
          try {
            Object.defineProperty(document, 'hidden', { get: () => false, configurable: true });
            Object.defineProperty(document, 'visibilityState', { get: () => 'visible', configurable: true });
            const stopVis = (e) => e.stopImmediatePropagation();
            document.addEventListener('visibilitychange', stopVis, true);
            document.addEventListener('webkitvisibilitychange', stopVis, true);
            window.addEventListener('pagehide', stopVis, true);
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
            playlistActive: \(p)
          };

          let wasMutedBeforeAd = false;
          let inAd = false;
          let adStartedAt = 0;
          let lastReported = '';
          let lastEndedUrl = '';
          let wasAudioOnly = \(a);
          const boundMedia = new WeakSet();
          const reportedLeaks = new Set();

          function postToNative(payload) {
            try {
              if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.litetune) {
                window.webkit.messageHandlers.litetune.postMessage(payload);
              }
            } catch {}
          }

          function reportShield(category, detail, count = 1) {
            postToNative({ type: 'shieldEvent', category, detail, count });
          }

          // ==================== LAYER 1: DEEP YOUTUBE JSON AD PRUNER ====================
          const AD_OBJECT_KEYS = [
            'adPlacements',
            'playerAds',
            'adSlots',
            'adBreakHeartbeatParams',
            'adBreakParams',
            'adSafetyReason',
            'endscreen'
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

          function pruneYouTubePayload(obj, depth = 0) {
            if (!obj || typeof obj !== 'object' || depth > 14) return 0;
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

            if (obj.playbackTracking && typeof obj.playbackTracking === 'object') {
              if (obj.playbackTracking.ptrackingUrl) { delete obj.playbackTracking.ptrackingUrl; stripped++; }
              if (obj.playbackTracking.atrUrl) { delete obj.playbackTracking.atrUrl; stripped++; }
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

          // Hook JSON.parse for YouTube / YT Music API payloads
          const origJsonParse = JSON.parse;
          JSON.parse = function(text, reviver) {
            const parsed = origJsonParse.call(this, text, reviver);
            try {
              const cfg = window.__ltConfig;
              if (cfg && cfg.adBlock && cfg.ytDeepPruner && parsed && typeof parsed === 'object') {
                const host = location.hostname || '';
                if (host.includes('youtube.com')) {
                  if ('adPlacements' in parsed || 'playerAds' in parsed || 'adSlots' in parsed || 'contents' in parsed || 'responseContext' in parsed) {
                    const n = pruneYouTubePayload(parsed, 0);
                    if (n > 0) reportShield('YT-JSON', 'ตัดโฆษณา YouTube ออกจากสตรีม JSON', n);
                  }
                }
              }
            } catch {}
            return parsed;
          };

          // Hook window.fetch to block ad endpoints & prune player JSON
          if (typeof window.fetch === 'function') {
            const origFetch = window.fetch;
            window.fetch = async function(input, init) {
              const cfg = window.__ltConfig;
              const url = typeof input === 'string' ? input : (input && input.url ? input.url : '');
              if (cfg && cfg.adBlock && url) {
                if (url.includes('/pagead/') || url.includes('/api/stats/ads') || url.includes('/ptracking') || url.includes('/get_midroll_info') || url.includes('doubleclick.net')) {
                  reportShield('NETWORK', url.slice(0, 64), 1);
                  return new Response('', { status: 204 });
                }
                if (cfg.trackerShield && (url.includes('/youtubei/v1/log_event') || url.includes('google-analytics.com') || url.includes('/analytics'))) {
                  reportShield('TRACKER', 'บล็อก Telemetry / Analytics', 1);
                  return new Response('{}', { status: 200, headers: { 'Content-Type': 'application/json' } });
                }
              }

              const resp = await origFetch.apply(this, arguments);
              try {
                if (cfg && cfg.adBlock && cfg.ytDeepPruner && url.includes('/youtubei/v1/') &&
                    (url.includes('/player') || url.includes('/next') || url.includes('/browse'))) {
                  const cloned = resp.clone();
                  const data = await cloned.json();
                  const n = pruneYouTubePayload(data, 0);
                  if (n > 0) {
                    reportShield('YT-API', 'สกัดโฆษณาก่อนเล่น (' + url.split('?')[0].split('/').pop() + ')', n);
                    return new Response(JSON.stringify(data), {
                      status: resp.status,
                      statusText: resp.statusText,
                      headers: resp.headers
                    });
                  }
                }
              } catch {}
              return resp;
            };
          }

          // Block tracker beacons (navigator.sendBeacon)
          if (navigator && typeof navigator.sendBeacon === 'function') {
            const origBeacon = navigator.sendBeacon.bind(navigator);
            navigator.sendBeacon = function(url, data) {
              const cfg = window.__ltConfig;
              if (cfg && cfg.adBlock && cfg.trackerShield && typeof url === 'string') {
                if (url.includes('log_event') || url.includes('pagead') || url.includes('analytics') || url.includes('doubleclick') || url.includes('ptracking')) {
                  reportShield('TRACKER', 'บล็อก Beacon ติดตามผู้ใช้', 1);
                  return true;
                }
              }
              return origBeacon(url, data);
            };
          }

          // Block ad popups (still allow Google / Spotify OAuth login popups)
          if (typeof window.open === 'function') {
            const origOpen = window.open.bind(window);
            window.open = function(url, target, features) {
              const cfg = window.__ltConfig;
              const u = String(url || '').toLowerCase();
              const isAuth = u.includes('accounts.google') || u.includes('accounts.spotify') || u.includes('appleid') || u.includes('oauth') || u.includes('login');
              if (cfg && cfg.adBlock && cfg.annoyanceBlocker && !isAuth) {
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
                .html5-endscreen,
                .ytp-endscreen-content,
                .ytp-ce-element,
                .ytp-ce-covering-overlay,
                .ytp-videowall-still,
                .ytp-autonav-endscreen-upnext-container,
                .ytp-autonav-endscreen-countdown-overlay,
                .ytp-upnext,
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

              if (cfg.hideShorts) {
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
                const safeSel = cfg.extraSelectors.filter(x => typeof x === 'string' && x.trim().length > 0).join(', ');
                if (safeSel) {
                  css += `
                    ${safeSel} {
                      display: none !important;
                    }
                  `;
                }
              }
            }

            if (cfg.audioOnly) {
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

          function notifyTrackEnded() {
            if (inAd) return;
            const url = location.href;
            if (url === lastEndedUrl) return;
            lastEndedUrl = url;
            postToNative({ type: 'trackEnded', url });
          }

          function bindMediaEvents() {
            const medias = document.querySelectorAll('audio, video');
            for (const m of medias) {
              if (!boundMedia.has(m)) {
                boundMedia.add(m);
                m.addEventListener('ended', notifyTrackEnded);
              }
              if (window.__ltConfig.playlistActive && !inAd && Number.isFinite(m.duration) && m.duration > 15) {
                if (!m.paused && m.currentTime > 0 && (m.duration - m.currentTime) <= 0.85) {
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

            const player = document.getElementById('movie_player');
            const video = document.querySelector('video');

            if (player && typeof player.getPlaybackQuality === 'function') {
              try {
                if (cfg.audioOnly) {
                  const q = player.getPlaybackQuality();
                  if (q && q !== 'tiny' && q !== 'unknown') {
                    if (typeof player.setPlaybackQualityRange === 'function') {
                      player.setPlaybackQualityRange('tiny', 'tiny');
                    }
                    if (typeof player.setPlaybackQuality === 'function') {
                      player.setPlaybackQuality('tiny');
                    }
                  }
                } else if (wasAudioOnly && !cfg.audioOnly) {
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
              } else if (inAd && video) {
                video.muted = window.__ltConfig.muted || wasMutedBeforeAd;
                try { video.playbackRate = Number(cfg.speed) || 1.0; } catch {}
                inAd = false;
              }

              // Kill post-roll static "Visit Advertiser" interstitial screen immediately
              const interstitial = document.querySelector('.ytp-ad-action-interstitial');
              if (interstitial) {
                interstitial.remove();
                reportShield('POST-AD', 'ลบหน้าโฆษณาหลังจบวิดีโอทันที', 1);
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
            const host = location.hostname || '';
            let title = document.title || '';
            let playing = false;
            let progress = 0;

            const media = document.querySelector('audio, video');
            if (media) {
              playing = !media.paused && !media.ended;
              if (Number.isFinite(media.duration) && media.duration > 0) {
                progress = Math.max(0, Math.min(1, media.currentTime / media.duration));
              }
            }

            if (host.startsWith('music.youtube.com')) {
              const t = document.querySelector('ytmusic-player-bar .title')?.textContent?.trim();
              const a = document.querySelector('ytmusic-player-bar .byline')?.textContent?.trim();
              if (t) title = a ? `${t} — ${a}` : t;
            }

            const pctBucket = Math.round(progress * 200);
            const key = `${playing ? '1' : '0'}|${pctBucket}|${title}`;
            if (key !== lastReported) {
              lastReported = key;
              postToNative({ type: 'nowPlaying', title, playing, progress });
            }
          }

          window.__ltUpdate = (audioOnly, adBlock) => {
            window.__ltConfig.audioOnly = !!audioOnly;
            window.__ltConfig.adBlock = !!adBlock;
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
            applyAudioAndSpeed();
          };

          window.__ltSetSpeed = (rate) => {
            window.__ltConfig.speed = Math.max(0.5, Math.min(2.0, Number(rate) || 1.0));
            applyAudioAndSpeed();
          };

          window.__ltSetPlaylistActive = (active) => {
            window.__ltConfig.playlistActive = !!active;
            lastEndedUrl = '';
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
            if (cmd === 'pause') {
              const medias = document.querySelectorAll('audio, video');
              for (const m of medias) {
                try { if (!m.paused) m.pause(); } catch {}
              }
              return;
            }
            if (cmd === 'playpause') {
              if (host.startsWith('music.youtube.com') && clickFirst(['#play-pause-button'])) return;
              if (host.includes('youtube.com') && clickFirst(['.ytp-play-button', '.icon-button[aria-label*="Pause"]', '.icon-button[aria-label*="Play"]'])) return;
              if (host.includes('soundcloud.com') && clickFirst(['.playControl'])) return;
              const m = document.querySelector('audio, video');
              if (m) { if (m.paused) m.play().catch(()=>{}); else m.pause(); }
              return;
            }
            if (cmd === 'next') {
              if (host.startsWith('music.youtube.com') && clickFirst(['.next-button'])) return;
              if (host.includes('youtube.com') && clickFirst(['.ytp-next-button'])) return;
              if (host.includes('soundcloud.com') && clickFirst(['.skipControl__next'])) return;
              if (typeof window.__ltRadioNext === 'function') window.__ltRadioNext();
              return;
            }
            if (cmd === 'prev') {
              if (host.startsWith('music.youtube.com') && clickFirst(['.previous-button'])) return;
              if (host.includes('youtube.com') && clickFirst(['.ytp-prev-button'])) return;
              if (host.includes('soundcloud.com') && clickFirst(['.skipControl__previous'])) return;
              if (typeof window.__ltRadioPrev === 'function') window.__ltRadioPrev();
              return;
            }
          };

          function reportAdLeak(kind, selector, domain, sampleText) {
            if (!window.__ltConfig.leakDetector) return;
            const host = location.hostname || '';
            const key = `${kind}|${host}|${selector}|${domain}`;
            if (reportedLeaks.has(key)) return;
            reportedLeaks.add(key);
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
            return classes.length ? `${tag}.${classes.join('.')}` : tag;
          }

          function scanForUnblockedAds() {
            const cfg = window.__ltConfig;
            if (!cfg || !cfg.adBlock || !cfg.leakDetector) return;
            const pageHost = (location.hostname || '').toLowerCase();

            // 1. Scan visible DOM elements that look like unblocked ads / sponsored cards
            try {
              const suspects = document.querySelectorAll(
                'ins.adsbygoogle, iframe[src*="ad"], [data-ad-slot], [data-ad-client], ytm-ad-slot-renderer, ytd-ad-slot-renderer, ad-slot-renderer, [class*="sponsored-"], [class*="ad-banner"]'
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

              // Detect visible YouTube/YT Music sponsored badge labels that slipped through
              if (pageHost.includes('youtube.com')) {
                const badges = document.querySelectorAll('span, div, yt-formatted-string, .badge-shape-wiz__text');
                let checked = 0;
                for (const b of badges) {
                  if (++checked > 300) break;
                  if (b.children.length > 0) continue;
                  const txt = (b.textContent || '').trim();
                  if (txt === 'Sponsored' || txt === 'ได้รับการสนับสนุน' || txt === 'Visit advertiser' || txt === 'ไปที่เว็บไซต์ของผู้ลงโฆษณา') {
                    const card = b.closest('ytm-rich-item-renderer, ytm-video-with-context-renderer, ytd-rich-item-renderer, ytd-compact-video-renderer, ytm-item-section-renderer') || b.parentElement;
                    if (card) {
                      const r = card.getBoundingClientRect();
                      if (r.width >= 40 && r.height >= 30) {
                        const sel = buildCssSelector(card);
                        reportAdLeak('SPONSOR-BADGE', sel, '', `${txt}: ${(card.innerText || '').trim().slice(0, 90)}`);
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
            ensureStyle();
            optimizeYouTube();
            applyAudioAndSpeed();
            bindMediaEvents();
            reportState();
          }, 450);

          setInterval(() => {
            scanForUnblockedAds();
          }, 3500);

          // Apply OTA hot-patch script from GitHub (if synced)
          try {
            \(otaPatchJS)
          } catch {}
        })();
        """
    }
}
