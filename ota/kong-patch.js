// KONG_TUBE OTA Hot-Patch Script (auto-updated directly from GitHub without reinstalling .ipa)
(() => {
  if (window.__kongOtaPatchApplied) return;
  window.__kongOtaPatchApplied = true;

  // Extra YouTube post-roll / survey / promo dismissal safeguard
  setInterval(() => {
    try {
      const cfg = window.__ltConfig;
      if (!cfg || !cfg.adBlock) return;
      const surveySkip = document.querySelector('.ytp-ad-survey-answer-button, .ytp-ad-skip-button-slot button, button[aria-label="Skip Ad"], button[aria-label="ข้ามโฆษณา"]');
      if (surveySkip) surveySkip.click();
    } catch {}
  }, 800);
})();
