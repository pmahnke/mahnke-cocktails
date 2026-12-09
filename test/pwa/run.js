// Browser test for the Barspoon PWA: runs the real sw.js, assets/pwa.js and offline.html
// in Chromium against a small stand-in site.   ROOT=<repo> node test/pwa/run.js
const http = require('http');
const fs = require('fs');
const path = require('path');
const { chromium } = require('playwright');

const ROOT = process.env.ROOT || path.join(__dirname, '..', '..');
const read = f => fs.readFileSync(path.join(ROOT, f), 'utf8');
const readBin = f => fs.readFileSync(path.join(ROOT, f));

// --- a tiny Liquid: just the few tags these files use ----------------------------------
function liquid(src, o) {
  src = src.replace(/^---\n[\s\S]*?\n---\n/, '');
  src = src.replace(/\{%-?\s*if site\.pwa == false\s*-?%\}([\s\S]*?)\{%-?\s*else\s*-?%\}([\s\S]*?)\{%-?\s*endif\s*-?%\}/,
                    (_, on, off) => o.pwaOff ? on : off);
  src = src.replace(/\{\{\s*site\.time \| date: "%Y%m%d%H%M%S"\s*\}\}/g, o.version);
  src = src.replace(/\{\{\s*site\.time \| date: ["']%s["']\s*\}\}/g, o.ts);
  src = src.replace(/\{\{\s*['"]([^'"]*)['"]\s*\|\s*relative_url\s*\}\}/g, '$1');
  const left = src.match(/\{\{|\{%/);
  if (left) throw new Error('unrendered Liquid left in file: ' + src.slice(left.index, left.index + 60));
  return src;
}

// --- the stand-in site ------------------------------------------------------------------
const state = { dropImages: 0, version: '20261204100000', ts: '1796000000', pwaOff: false, hits: {} };
const SLUGS = ['gin_a', 'gin_b', 'rye_c', 'rum_d', 'vodka_e', 'tequila_f', 'whisky_g', 'brandy_h', 'sour_i', 'fizz_j', 'punch_k', 'flip_l'];
const INDEX = [
  { u: '/recipe/gin_a/', t: 'Gin A', s: 4.5, d: 'A bright gin sour with lime.', x: '', g: 'sour Gin', b: 'Ingredients Gin Fresh Lime Juice Simple Syrup' },
  { u: '/recipe/gin_b/', t: 'Gin B', s: 3, d: '', x: 'A long drink of gin and tonic water with a twist of citrus that goes on for quite a while so it is cut short at some point in the sentence, because the excerpt is only shown up to two hundred and twenty characters in the results list, no more.', g: 'highball Gin', b: 'Ingredients Gin Tonic' },
  { u: '/recipe/rye_c/', t: 'Rye C', s: 5, d: 'Stirred and strong.', x: '', g: 'stirred Rye Whiskey', b: 'Ingredients Rye Whiskey Sweet Vermouth Angostura Bitters' },
  { u: '/recipe/rum_d/', t: 'Rum D', s: 0, d: 'Caf\u00e9 style rum drink with gin as a splash.', x: '', g: 'tiki Rum', b: 'Ingredients Rum Coffee Liqueur' }
].concat(Array.from({ length: 30 }, (_, i) => ({ u: '/recipe/fizz_' + i + '/', t: 'Fizz ' + i, s: 0, d: 'A fizz with gin.', x: '', g: 'fizz Gin', b: 'Ingredients Gin Soda' })));
const SCRIPT = () => state.pwaOff ? '' : `<script src="/assets/pwa.js?${state.ts}" defer></script>`;
const page = (title, body) => `<!doctype html><html><head><meta charset="utf-8"><title>${title}</title>` +
  `<link rel="manifest" href="/manifest.webmanifest"><link rel="stylesheet" href="/assets/css/style.css?${state.ts}"></head>` +
  `<body><main>${body}</main><script src="/assets/local.js?${state.ts}"></script>${SCRIPT()}</body></html>`;

function route(p) {
  if (p === '/sw.js') return ['application/javascript', liquid(read('sw.js'), state)];
  if (p === '/assets/pwa.js') return ['application/javascript', read('assets/pwa.js')];
  if (p === '/offline-search/') return ['text/html', page('Search the recipes', liquid(read('offline-search.html'), state))];
  if (p === '/assets/offline-search.js') return ['application/javascript', read('assets/offline-search.js')];
  if (p === '/search-index.json') return ['application/json', JSON.stringify(INDEX)];
  if (p === '/offline/') return ['text/html', page('offline', liquid(read('offline.html'), state))];
  if (p === '/manifest.webmanifest') return ['application/manifest+json', read('manifest.webmanifest')];
  if (p.startsWith('/assets/icons/')) return ['image/png', readBin('assets/icons/icon-192.png')];
  if (p === '/assets/css/style.css') return ['text/css', 'body{font-family:sans-serif}'];
  if (p === '/assets/local.js') return ['application/javascript', 'window.__local=1;'];
  if (p === '/assets/images/recipe_bar.png') return ['image/png', readBin('assets/icons/icon-192.png')];
  if (p.startsWith('/assets/images/')) return ['image/svg+xml', '<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10"><rect width="10" height="10"/></svg>'];
  if (p === '/') return ['text/html', page('The Barspoon home', `<h1>Home v${state.version}</h1>` + SLUGS.map(s => `<a href="/recipe/${s}/">${s}</a>`).join(' '))];
  if (p === '/all_cocktails/') return ['text/html', page('All cocktails', '<h1>All</h1>')];
  if (p === '/sitemap.xml') return ['application/xml', '<urlset>' + SLUGS.map(s => `<url><loc>https://thebarspoon.com/recipe/${s}/</loc></url>`).join('') + '<url><loc>https://thebarspoon.com/about/</loc></url></urlset>'];
  let m = p.match(/^\/recipe\/([a-z_]+)\/$/);
  if (m && SLUGS.includes(m[1])) return ['text/html', page(`${m[1]} Cocktail Recipe`, `<h1>Recipe ${m[1]}</h1><img id="hero" src="/assets/images/cocktail_${m[1]}_dynamic.svg" width="10" height="10">`)];
  if (p === '/cgi-bin/cocktail_search.cgi') return ['text/html', page('results', '<h1>Search results</h1>')];
  return null;
}

let server, port = 0;
function handler(req, res) {
  const u = new URL(req.url, 'http://x');
  state.hits[u.pathname] = (state.hits[u.pathname] || 0) + 1;
  if (/^\/recipe\/[a-z_]+$/.test(u.pathname)) { res.writeHead(301, { Location: u.pathname + '/' }); return res.end(); }
  if (state.dropImages > 0 && u.pathname === '/assets/images/flaky.svg') { state.dropImages--; return req.socket.destroy(); }   // a dropped phone connection
  const r = route(u.pathname);
  if (!r) { res.writeHead(404, { 'Content-Type': 'text/html' }); return res.end('<h1>404</h1>'); }
  res.writeHead(200, { 'Content-Type': r[0], 'Cache-Control': 'no-cache', 'Date': new Date().toUTCString() });
  res.end(r[1]);
}
const up = () => new Promise(r => { server = http.createServer(handler); server.listen(port, '127.0.0.1', () => { port = server.address().port; r(); }); });
const down = () => new Promise(r => { server.closeAllConnections(); server.close(() => r()); });

// --- the checks -------------------------------------------------------------------------
let pass = 0, fail = 0;
const check = (name, ok, extra) => { if (ok) { pass++; console.log('ok   ' + name); } else { fail++; console.log('FAIL ' + name + (extra ? '\n     ' + extra : '')); } };
const sleep = ms => new Promise(r => setTimeout(r, ms));

(async () => {
  await up();
  const base = () => `http://localhost:${port}`;
  const browser = await chromium.launch();
  const ctx = await browser.newContext();
  const pg = await ctx.newPage();
  const errors = [];
  pg.on('pageerror', e => errors.push(String(e)));
  let loads = 0; pg.on('load', () => loads++);

  // 1. first visit installs the worker, without a reload loop
  await pg.goto(base() + '/');
  await pg.waitForFunction(() => navigator.serviceWorker && navigator.serviceWorker.controller, null, { timeout: 15000 });
  await sleep(1500);
  check('service worker installed and controlling the page', true);
  check('first install does not reload the page', loads === 1, 'loads=' + loads);

  // 2. every recipe page is saved in the background
  await pg.waitForFunction(() => localStorage.getItem('barspoonWarmedAt'), null, { timeout: 40000 });
  const saved = await pg.evaluate(async () => (await (await caches.open('barspoon-pages-v1')).keys()).map(r => new URL(r.url).pathname));
  check('all ' + SLUGS.length + ' recipe pages saved', SLUGS.every(s => saved.includes(`/recipe/${s}/`)), JSON.stringify(saved));
  check('non-recipe pages (about) are not bulk-saved', !saved.includes('/about/'));
  const shell = await pg.evaluate(async () => { const c = await caches.open((await caches.keys()).find(k => k.startsWith('barspoon-shell-'))); return (await c.keys()).map(r => new URL(r.url).pathname); });
  check('shell has offline page, css, scripts and home', ['/offline/', '/assets/css/style.css', '/assets/local.js', '/'].every(p => shell.includes(p)), JSON.stringify(shell));

  // 3. view a recipe online so its image is saved
  await pg.goto(base() + '/recipe/gin_a/');
  await pg.waitForFunction(() => document.getElementById('hero').complete && document.getElementById('hero').naturalWidth > 0);
  await sleep(500);
  const imgs = await pg.evaluate(async () => (await (await caches.open('barspoon-images-v1')).keys()).map(r => new URL(r.url).pathname));
  check('viewed recipe image saved', imgs.includes('/assets/images/cocktail_gin_a_dynamic.svg'), JSON.stringify(imgs));

  // 4. go offline for real: the server stops answering
  await down();
  let r = await pg.goto(base() + '/recipe/rum_d/');
  check('unvisited-but-saved recipe opens offline', r && r.ok() && (await pg.textContent('h1')) === 'Recipe rum_d');
  check('...served by the service worker', r.fromServiceWorker());
  r = await pg.goto(base() + '/recipe/rum_d');                     // no trailing slash
  check('recipe URL without trailing slash is not a failure offline', r !== null);
  await pg.goto(base() + '/');
  check('home page opens offline (network-first falls back to saved copy)', (await pg.textContent('h1')).startsWith('Home v'));
  r = await pg.goto(base() + '/recipe/gin_a/');
  const imgOk = await pg.evaluate(() => document.getElementById('hero').complete && document.getElementById('hero').naturalWidth > 0);
  check('saved recipe image shows offline', imgOk);
  r = await pg.goto(base() + '/never_saved/');
  check('unsaved page shows the offline page', (await pg.textContent('h2')) === "You're offline");
  await pg.waitForFunction(() => document.querySelectorAll('#offline-list li').length > 0);
  check('offline page lists the saved recipes', (await pg.$$eval('#offline-list li', l => l.length)) === SLUGS.length);
  check('...with readable names', (await pg.$$eval('#offline-list a', l => l.map(a => a.textContent))).includes('Gin A'));
  await pg.fill('#offline-filter', 'gin');
  check('...and a working filter', (await pg.$$eval('#offline-list li', l => l.length)) === 2);
  r = await pg.goto(base() + '/all_cocktails/');
  check('a page saved only in the shell opens offline', (await pg.textContent('h1')) === 'All');
  await pg.goto(base() + '/cgi-bin/cocktail_search.cgi?a=search&q=gin');
  check('a search with no signal lands on the offline search page', pg.url().indexOf('/offline-search/?q=gin') > 0, pg.url());
  await pg.waitForFunction(() => document.querySelectorAll('#os-results tr.home_table').length > 0);
  check('...which shows results for the saved list', (await pg.textContent('#os-status')).startsWith('33 recipes'), await pg.textContent('#os-status'));
  check('...best first (title match, then stars)', (await pg.$$eval('#os-results tr.home_table a', l => l.slice(0, 2).map(a => a.textContent))).join() === 'Gin A,Gin B');
  check('...25 to a page, with Show more', (await pg.$$eval('#os-results tr.home_table', l => l.length)) === 25);
  await pg.click('#os-results button');
  check('...Show more adds the rest', (await pg.$$eval('#os-results tr.home_table', l => l.length)) === 33);
  check('...words are highlighted', (await pg.$$eval('#os-results mark', l => l.length)) > 0);
  check('...long excerpts are cut', (await pg.$$eval('#os-results p', l => l.some(p => p.textContent.endsWith('\u2026')))));
  await pg.fill('#os-q', '"rye whiskey" vermouth');
  await pg.press('#os-q', 'Enter');
  await pg.waitForFunction(() => document.getElementById('os-status').textContent.startsWith('1 recipe'));
  check('typing a new search on the page works (phrase and word)', (await pg.textContent('#os-results a')) === 'Rye C');
  await pg.fill('#os-q', 'cafe');
  await pg.press('#os-q', 'Enter');
  await pg.waitForFunction(() => document.getElementById('os-status').textContent.startsWith('1 recipe'));
  check('accents are ignored (cafe finds Caf\u00e9)', (await pg.textContent('#os-results a')) === 'Rum D');
  await pg.fill('#os-q', 'zzzz');
  await pg.press('#os-q', 'Enter');
  await pg.waitForFunction(() => document.getElementById('os-status').textContent.startsWith('No recipes'));
  check('no match says so', true);
  await pg.goto(base() + '/cgi-bin/cocktail_search.cgi?a=rate&id=1');
  check('other cgi pages offline still show the offline page', (await pg.textContent('h2')) === "You're offline");

  // 5. back online: an edited recipe page refreshes in the background
  await up();
  const hitsBefore = state.hits['/recipe/gin_b/'] || 0;
  await pg.goto(base() + '/recipe/gin_b/');
  await sleep(800);
  check('saved page is shown at once and refreshed from the network', (state.hits['/recipe/gin_b/'] || 0) > hitsBefore);

  // 5b. an image request that drops once is retried; one that keeps failing gives a blank, not a broken icon
  const flakyImageShows = async (name, drops) => {
    state.dropImages = drops;
    return pg.evaluate(async u => {
      const i = new Image(); i.src = u + '?' + Math.random();
      await new Promise(r => { i.onload = r; i.onerror = r; });
      return i.complete && i.naturalWidth > 0;
    }, '/assets/images/' + name);
  };
  check('an image that fails once is retried and shows', await flakyImageShows('flaky.svg', 1));
  check('an image that keeps failing is a blank, not a broken icon', await flakyImageShows('flaky.svg', 99));
  state.dropImages = 0;

  // 6. a new deploy: the banner appears, Refresh switches to the new version
  state.version = '20261205090000'; state.ts = '1796100000';
  await pg.goto(base() + '/');
  await pg.evaluate(() => navigator.serviceWorker.getRegistration().then(r => r.update()));
  await sleep(3000);
  check('no update banner in an ordinary browser tab', (await pg.$('#pwa-update')) === null);
  // the installed app shows it (barspoonBanner stands in for display-mode: standalone); the waiting worker is noticed at page load
  await pg.evaluate(() => localStorage.setItem('barspoonBanner', '1'));
  await pg.goto(base() + '/');
  await pg.waitForSelector('#pwa-update', { timeout: 15000 });
  check('update banner appears after a new build', true);
  // a second build lands before the person taps Refresh: the worker the banner was made for is replaced
  state.version = '20261205093000'; state.ts = '1796100500';
  await pg.evaluate(() => navigator.serviceWorker.getRegistration().then(r => r.update()));
  await sleep(2000);
  await Promise.all([pg.waitForEvent('load'), pg.click('#pwa-update button')]);
  await pg.waitForFunction(v => navigator.serviceWorker.controller && navigator.serviceWorker.controller.scriptURL.includes('sw.js'), state.version);
  const names = await pg.evaluate(() => caches.keys());
  const shells = names.filter(n => n.startsWith('barspoon-shell-'));
  check('old shell cache removed, only the new one remains', shells.length === 1 && shells[0].endsWith(state.version), JSON.stringify(names));
  check('recipe and image caches survive the update', names.includes('barspoon-pages-v1') && names.includes('barspoon-images-v1'));
  check('no banner left after the refresh', (await pg.$('#pwa-update')) === null);

  // 7. the kill switch removes the app from the device
  state.pwaOff = true;
  await pg.evaluate(() => navigator.serviceWorker.getRegistration().then(r => r.update()));
  let left = [], regs = 1;
  for (let i = 0; i < 40; i++) {
    await sleep(300);
    try { regs = await pg.evaluate(async () => (await navigator.serviceWorker.getRegistrations()).length);
          left = await pg.evaluate(() => caches.keys()); } catch (e) { continue; }
    if (regs === 0 && left.filter(k => k.startsWith('barspoon-')).length === 0) break;
  }
  check('pwa: false unregisters the worker and clears its caches', left.filter(k => k.startsWith('barspoon-')).length === 0, JSON.stringify(left));

  check('no JavaScript errors on any page', errors.length === 0, errors.join('; '));
  await browser.close(); await down();
  console.log('\n' + pass + ' passed, ' + fail + ' failed');
  process.exit(fail ? 1 : 0);
})().catch(e => { console.error('TEST CRASHED', e); process.exit(2); });
