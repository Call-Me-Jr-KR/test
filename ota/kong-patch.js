// KONG_TUBE OTA Hot-Patch Script (auto-updated directly from GitHub without reinstalling .ipa)
(() => {
  if (window !== window.top) return;
  const host = (location.hostname || '').toLowerCase();
  if (!host.includes('youtube.com')) return;
  if (window.__kongOtaPatchApplied) return;
  window.__kongOtaPatchApplied = true;

  // Extra YouTube post-roll / survey / promo dismissal safeguard (main frame YouTube only)
  setInterval(() => {
    try {
      if (document.hidden) return;
      const cfg = window.__ltConfig;
      if (!cfg || !cfg.adBlock) return;
      const surveySkip = document.querySelector('.ytp-ad-survey-answer-button, .ytp-ad-skip-button-slot button, button[aria-label="Skip Ad"], button[aria-label="ข้ามโฆษณา"]');
      if (surveySkip && surveySkip.offsetParent !== null) surveySkip.click();
    } catch {}
  }, 1000);
})();
