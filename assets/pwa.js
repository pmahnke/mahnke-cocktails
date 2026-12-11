/*
 * pwa.js - registers the service worker (sw.js), shows an "update available" banner,
 * and, when it is wanted (installed app, or the footer link), saves the recipe pages for offline use.
 */
(function () {
  // Installed app only (added to the home screen): it has no browser toolbar, so give it a Back button.
  // The site's own pages are plain links, so history.back() always works; with no history it goes home.
  function addBackButton() {
    if (!isStandalone() || location.pathname === '/' || document.getElementById('pwa-back')) return;
    var bar = document.createElement('div');
    bar.id = 'pwa-back';
    bar.className = 'no-print';
    bar.style.cssText = 'position:sticky;top:0;z-index:9000;background:#fff;border-bottom:1px solid #ddd;';
    var btn = document.createElement('button');
    btn.type = 'button';
    btn.textContent = '\u2039 Back';
    btn.setAttribute('aria-label', 'Go back');
    btn.style.cssText = 'display:block;min-height:44px;padding:.4rem 1rem;border:0;background:none;color:inherit;font:inherit;cursor:pointer;';
    btn.addEventListener('click', function () {
      if (history.length > 1) history.back(); else window.location.href = '/';
    });
    bar.appendChild(btn);
    document.body.insertBefore(bar, document.body.firstChild);
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', addBackButton);
  else addBackButton();

  if (!('serviceWorker' in navigator)) return;
  var hadController = !!navigator.serviceWorker.controller;
  var refreshing = false;

  // The "new version" banner is for the installed app, which has no reload button. Ordinary browser tabs
  // pick the new version up on the next visit. (localStorage barspoonBanner = 1 shows it anyway: used by test/pwa/run.js.)
  function bannerWanted() { return isStandalone() || stored('barspoonBanner') === '1'; }

  function showUpdateBanner(worker) {
    if (!bannerWanted() || document.getElementById('pwa-update')) return;
    var bar = document.createElement('div');
    bar.id = 'pwa-update';
    bar.setAttribute('role', 'status');
    bar.style.cssText = 'position:fixed;left:0;right:0;bottom:0;z-index:9999;padding:.75rem 1rem;' +
      'background:#222;color:#fff;text-align:center;font-size:1rem;';
    bar.appendChild(document.createTextNode('A new version of The Barspoon is ready. '));
    var btn = document.createElement('button');
    btn.type = 'button';
    btn.textContent = 'Refresh';
    btn.style.cssText = 'margin-left:.5rem;padding:.25rem .9rem;cursor:pointer;';
    btn.addEventListener('click', function () {
      btn.disabled = true;
      btn.textContent = 'Refreshing\u2026';
      refreshing = true;
      // Ask the worker that is waiting right now: the one this banner was made for may have been
      // replaced by a newer build since, and a replaced worker ignores messages.
      navigator.serviceWorker.getRegistration().then(function (reg) {
        var w = reg && reg.waiting;
        if (w) w.postMessage({ type: 'SKIP_WAITING' });
        else window.location.reload();                       // already switched over: just load the new page
      }).catch(function () { window.location.reload(); });
      // If nothing has switched over after a few seconds, reload anyway (it picks the newest up next time)
      setTimeout(function () { window.location.reload(); }, 4000);
    });
    bar.appendChild(btn);
    document.body.appendChild(bar);
  }

  function watch(reg) {
    // a new version already waiting (the page was opened after it downloaded)
    if (reg.waiting && navigator.serviceWorker.controller) showUpdateBanner(reg.waiting);
    reg.addEventListener('updatefound', function () {
      var w = reg.installing;
      if (!w) return;
      w.addEventListener('statechange', function () {
        if (w.state === 'installed' && navigator.serviceWorker.controller) showUpdateBanner(w);
      });
    });
    // an app left open for days: look for a new version when it comes back to the front
    document.addEventListener('visibilitychange', function () {
      if (document.visibilityState === 'visible') reg.update().catch(function () {});
    });
  }

  navigator.serviceWorker.addEventListener('controllerchange', function () {
    // the first install also changes the controller; only reload after the person chose "Refresh"
    if (hadController && refreshing) window.location.reload();
  });

  // Saving every recipe page (about 0.5 MB in all) for offline use only happens when it is wanted:
  //  - automatically in the installed app (it opens from the home screen), and
  //  - after someone taps "Save all recipes for offline use" in the footer.
  // It never runs for crawlers or headless browsers, and "turn off" in the footer undoes it.
  var WARM_KEY = 'barspoonWarmedAt';
  var WANT_KEY = 'barspoonOffline';                    // '1' = wanted, '0' = turned off, missing = not asked
  var PAGE_CACHE = 'barspoon-pages-v1';                // same name as in sw.js
  var WARM_EVERY_MS = 7 * 24 * 3600 * 1000;
  var warming = false;
  var ui = function () {};

  function stored(k) { try { return localStorage.getItem(k); } catch (e) { return null; } }
  function store(k, v) {
    try { if (v === null) localStorage.removeItem(k); else localStorage.setItem(k, String(v)); } catch (e) { /* private mode */ }
  }
  function isStandalone() {
    return (window.matchMedia && window.matchMedia('(display-mode: standalone)').matches) || navigator.standalone === true;
  }
  function looksLikeBot() {
    return navigator.webdriver === true || /bot|crawl|spider|headless|lighthouse|preview|monitor/i.test(navigator.userAgent || '');
  }
  function wantsOffline() {
    var w = stored(WANT_KEY);
    return w === '1' || (isStandalone() && w !== '0');
  }

  function warmRecipes(force) {
    if (warming) return;
    if (!navigator.onLine) { ui('offline'); return; }
    if (!force) {
      if (!wantsOffline() || looksLikeBot()) return;
      if (Date.now() - Number(stored(WARM_KEY) || 0) < WARM_EVERY_MS) return;
      var c = navigator.connection;
      if (c && (c.saveData || /(^|-)2g$/.test(c.effectiveType || ''))) return;
    }
    warming = true;
    ui('working', 0, 0);
    fetch('/sitemap.xml', { credentials: 'same-origin' }).then(function (r) { return r.text(); }).then(function (xml) {
      var urls = [];
      xml.replace(/<loc>([^<]+)<\/loc>/g, function (_, loc) {
        try {
          var p = new URL(loc).pathname;
          if (/^\/recipe\/[^/]+\/$/.test(p)) urls.push(p);
        } catch (e) { /* skip */ }
      });
      var total = urls.length, i = 0, active = 0, failed = 0, done = 0;
      if (!total) { warming = false; ui('failed'); return; }
      (function next() {
        while (active < 4 && i < total) {
          active++;
          fetch(urls[i++], { headers: { Accept: 'text/html' }, credentials: 'same-origin' })
            .catch(function () { failed++; })
            .then(function () { active--; done++; ui('working', done, total); setTimeout(next, 120); });
        }
        if (active === 0 && i >= total) {
          warming = false;
          if (!failed) { store(WARM_KEY, Date.now()); ui('done'); } else { ui('failed'); }
        }
      })();
    }).catch(function () { warming = false; ui('failed'); });
  }

  // the footer link: "Save all recipes for offline use" / "Saving recipes... 120 of 524" / "Saved for offline (turn off)"
  function setupOfflineLink() {
    var wrap = document.getElementById('save-offline-wrap');
    var link = document.getElementById('save-offline');
    if (!wrap || !link || looksLikeBot()) return;
    wrap.hidden = false;
    function show(text) { link.textContent = text; }
    function idle() {
      if (wantsOffline() && Number(stored(WARM_KEY) || 0) > 0) show('Saved for offline (turn off)');
      else show('Save all recipes for offline use');
    }
    ui = function (state, done, total) {
      if (state === 'working') show(total ? 'Saving recipes… ' + done + ' of ' + total : 'Saving recipes…');
      else if (state === 'failed') show('Could not save every recipe – tap to try again');
      else if (state === 'offline') show('You are offline – try again with a connection');
      else idle();
    };
    link.addEventListener('click', function (e) {
      e.preventDefault();
      if (warming) return;
      if (wantsOffline() && Number(stored(WARM_KEY) || 0) > 0) {        // turn off
        store(WANT_KEY, '0');
        store(WARM_KEY, null);
        if (window.caches) caches.delete(PAGE_CACHE).catch(function () {});
        idle();
        return;
      }
      store(WANT_KEY, '1');
      warmRecipes(true);
    });
    idle();
  }

  window.addEventListener('load', function () {
    navigator.serviceWorker.register('/sw.js', { scope: '/' }).then(function (reg) {
      watch(reg);
      setupOfflineLink();
      navigator.serviceWorker.ready.then(function () {
        var go = function () { warmRecipes(false); };
        if ('requestIdleCallback' in window) requestIdleCallback(go, { timeout: 10000 });
        else setTimeout(go, 4000);
      });
    }).catch(function () { /* no service worker (for example on plain http): the site still works */ });
  });
})();
