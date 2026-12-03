import Foundation

/// Ad blocking for the embedded YouTube page:
///  1. `rules`  — WebKit content rules that block ad/tracking servers outright.
///  2. `script` — runs before YouTube's own code: strips ad data out of the player's JSON,
///                hides ad boxes, and skips/fast-forwards any video ad that still gets through.
enum AdBlock {
    static var enabled: Bool { UserDefaults.standard.object(forKey: "blockAds") as? Bool ?? true }

    static let rules = #"""
    [
      {"trigger": {"url-filter": "doubleclick\\.net"}, "action": {"type": "block"}},
      {"trigger": {"url-filter": "googlesyndication\\.com"}, "action": {"type": "block"}},
      {"trigger": {"url-filter": "googleadservices\\.com"}, "action": {"type": "block"}},
      {"trigger": {"url-filter": "youtube\\.com/api/stats/ads"}, "action": {"type": "block"}},
      {"trigger": {"url-filter": "youtube\\.com/pagead/"}, "action": {"type": "block"}},
      {"trigger": {"url-filter": "youtube\\.com/ptracking"}, "action": {"type": "block"}},
      {"trigger": {"url-filter": "youtube\\.com/get_midroll_"}, "action": {"type": "block"}}
    ]
    """#

    static let script = #"""
    (function () {
      if (window.__tbAds || !/(^|\.)youtube\.com$/.test(location.hostname)) return;
      window.__tbAds = true;

      // 1) Remove ad data from player responses before YouTube reads it.
      const KEYS = ['adPlacements', 'playerAds', 'adSlots', 'adBreakHeartbeatParams'];
      function prune(o) {
        if (!o || typeof o !== 'object') return o;
        if (Array.isArray(o)) { o.forEach(prune); return o; }
        for (const k of KEYS) if (k in o) delete o[k];
        if (o.playerResponse) prune(o.playerResponse);
        return o;
      }
      const jp = JSON.parse;
      JSON.parse = function () { return prune(jp.apply(this, arguments)); };
      const rj = Response.prototype.json;
      Response.prototype.json = function () { return rj.apply(this, arguments).then(prune); };
      let ipr;
      try {
        Object.defineProperty(window, 'ytInitialPlayerResponse', {
          configurable: true, get() { return ipr; }, set(v) { ipr = prune(v); }
        });
      } catch (e) {}

      // 2) Hide ad boxes on pages.
      const css = '#player-ads, #masthead-ad, ytd-ad-slot-renderer, ytd-in-feed-ad-layout-renderer,' +
        'ytd-banner-promo-renderer, ytd-promoted-sparkles-web-renderer, ytd-display-ad-renderer,' +
        'ytd-companion-slot-renderer, ytd-action-companion-ad-renderer, .ytp-ad-overlay-container,' +
        'ytd-merch-shelf-renderer, ytd-statement-banner-renderer, ytmusic-mealbar-promo-renderer,' +
        'ytd-rich-item-renderer:has(ytd-ad-slot-renderer) { display: none !important; }';
      function addStyle() {
        const s = document.createElement('style');
        s.textContent = css;
        (document.head || document.documentElement).appendChild(s);
      }
      if (document.documentElement) addStyle(); else document.addEventListener('DOMContentLoaded', addStyle);

      // 3) Skip any video ad that still plays, and remove the "ad blockers not allowed" popup.
      let inAd = false;
      setInterval(function () {
        const p = document.getElementById('movie_player');
        const v = document.querySelector('#movie_player video') || document.querySelector('video');
        if (p && v && (p.classList.contains('ad-showing') || p.classList.contains('ad-interrupting'))) {
          const skip = document.querySelector('.ytp-skip-ad-button, .ytp-ad-skip-button, .ytp-ad-skip-button-modern');
          if (skip) skip.click();
          v.muted = true;
          v.playbackRate = 16;
          if (isFinite(v.duration) && v.duration > 0) v.currentTime = v.duration;
          inAd = true;
        } else if (inAd && v) {
          v.muted = false;
          v.playbackRate = 1;
          inAd = false;
        }
        const nag = document.querySelector('ytd-enforcement-message-view-model');
        if (nag) {
          const dlg = nag.closest('tp-yt-paper-dialog');
          if (dlg) dlg.remove();
          const bd = document.querySelector('tp-yt-iron-overlay-backdrop');
          if (bd) bd.remove();
          if (v && v.paused) v.play();
        }
      }, 300);
    })();
    """#
}
