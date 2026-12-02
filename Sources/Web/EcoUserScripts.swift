import Foundation

enum EcoUserScripts {
    static func buildInitScript(
        audioOnly: Bool,
        adBlock: Bool,
        volume: Int,
        muted: Bool,
        speed: Double,
        playlistActive: Bool
    ) -> String {
        let a = audioOnly ? "true" : "false"
        let b = adBlock ? "true" : "false"
        let m = muted ? "true" : "false"
        let p = playlistActive ? "true" : "false"
        let v = max(0, min(100, volume))
        let s = String(format: "%.2f", max(0.5, min(2.0, speed)))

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
            volume: \(v),
            muted: \(m),
            speed: \(s),
            playlistActive: \(p)
          };

          let wasMutedBeforeAd = false;
          let inAd = false;
          let lastReported = '';
          let lastEndedUrl = '';
          let wasAudioOnly = \(a);
          const boundMedia = new WeakSet();

          function postToNative(payload) {
            try {
              if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.litetune) {
                window.webkit.messageHandlers.litetune.postMessage(payload);
              }
            } catch {}
          }

          function ensureStyle() {
            const id = 'litetune-eco-style';
            let el = document.getElementById(id);
            const cfg = window.__ltConfig;
            const host = location.hostname || '';
            const isYT = host.includes('youtube.com') && !host.startsWith('music.');
            const isYTM = host.startsWith('music.youtube.com');

            // Hide YouTube mobile bottom pivot bar so it doesn't double-stack with KONG_TUBE's native tab bar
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
                ytd-display-ad-renderer,
                ytm-promoted-sparkles-web-renderer,
                ytm-companion-ad-renderer,
                ad-slot-renderer,
                ytmusic-mealbar-promo-renderer,
                .ytp-ad-overlay-container,
                .ytp-ad-module,
                #player-ads,
                .ad-container {
                  display: none !important;
                }
              `;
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
                    content: "KONG_TUBE • Audio-Only Mode (แตะปุ่ม Video ด้านบนเพื่อดูภาพ)";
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
                }
                const ratio = Math.max(0, Math.min(1, cfg.volume / 100));
                m.volume = ratio;
                if (!inAd && Math.abs((m.playbackRate || 1.0) - targetRate) > 0.01) {
                  m.playbackRate = targetRate;
                }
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
                  // Switching back to Video Mode: restore crisp Auto/HD video quality immediately!
                  if (typeof player.setPlaybackQualityRange === 'function') {
                    player.setPlaybackQualityRange('small', 'hd1080');
                  }
                  if (typeof player.setPlaybackQuality === 'function') {
                    player.setPlaybackQuality('default');
                  }
                  if (video) {
                    video.style.removeProperty('opacity');
                  }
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
                }
                video.muted = true;
                if (Number.isFinite(video.duration) && video.duration > 0 && video.currentTime < video.duration - 0.15) {
                  try { video.currentTime = video.duration - 0.05; } catch {}
                }
                const skipBtn = document.querySelector('.ytp-skip-ad-button, .ytp-ad-skip-button, .ytp-ad-skip-button-modern');
                if (skipBtn) skipBtn.click();
              } else if (inAd && video) {
                video.muted = window.__ltConfig.muted || wasMutedBeforeAd;
                inAd = false;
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
          }, 1000);
        })();
        """
    }
}
