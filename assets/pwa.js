/*
 * pwa.js - registers the service worker (sw.js), shows an "update available" banner,
 * and quietly saves the recipe pages for offline use.
 */
(function () {
  if (!('serviceWorker' in navigator)) return;
  var hadController = !!navigator.serviceWorker.controller;
  var refreshing = false;

  function showUpdateBanner(worker) {
    if (document.getElementById('pwa-update')) return;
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

  // Save every recipe page (about 0.5 MB in all) so the whole site works offline.
  var WARM_KEY = 'barspoonWarmedAt';
  var WARM_EVERY_MS = 7 * 24 * 3600 * 1000;
  function warmRecipes() {
    try {
      var last = Number(localStorage.getItem(WARM_KEY) || 0);
      if (Date.now() - last < WARM_EVERY_MS) return;
    } catch (e) { /* private mode: warm anyway */ }
    var c = navigator.connection;
    if (!navigator.onLine || (c && (c.saveData || /(^|-)2g$/.test(c.effectiveType || '')))) return;

    fetch('/sitemap.xml', { credentials: 'same-origin' }).then(function (r) { return r.text(); }).then(function (xml) {
      var urls = [];
      xml.replace(/<loc>([^<]+)<\/loc>/g, function (_, loc) {
        try {
          var p = new URL(loc).pathname;
          if (/^\/recipe\/[^/]+\/$/.test(p)) urls.push(p);
        } catch (e) { /* skip */ }
      });
      var i = 0, active = 0, failed = 0;
      (function next() {
        while (active < 4 && i < urls.length) {
          active++;
          fetch(urls[i++], { headers: { Accept: 'text/html' }, credentials: 'same-origin' })
            .catch(function () { failed++; })
            .then(function () { active--; setTimeout(next, 120); });
        }
        if (active === 0 && i >= urls.length) {
          if (!failed) { try { localStorage.setItem(WARM_KEY, String(Date.now())); } catch (e) { /* ignore */ } }
        }
      })();
    }).catch(function () { /* try again next visit */ });
  }

  window.addEventListener('load', function () {
    navigator.serviceWorker.register('/sw.js', { scope: '/' }).then(function (reg) {
      watch(reg);
      navigator.serviceWorker.ready.then(function () {
        if ('requestIdleCallback' in window) requestIdleCallback(warmRecipes, { timeout: 10000 });
        else setTimeout(warmRecipes, 4000);
      });
    }).catch(function () { /* no service worker (for example on plain http): the site still works */ });
  });
})();
