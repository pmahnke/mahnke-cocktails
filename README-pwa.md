# The Barspoon web app (PWA)

thebarspoon.com can be installed as an app (Android/Chrome: "Install app"; iPhone/iPad Safari: Share → "Add to Home Screen").
Once installed, recipes you've opened work offline. Every recipe page is saved for offline use only when wanted: automatically in the installed app, or when someone taps "Save all recipes for offline use" in the footer (never for crawlers or headless browsers; "turn off" in the footer undoes it).

## What it does
- Shell (css, scripts, logo, offline page) is saved at install and replaced on every Jekyll build.
- Recipe pages: shown instantly from the saved copy, refreshed from the network in the background.
- Home page: network first (4 s), saved copy if offline.
- Recipe images: saved as you view them (max 800, refreshed weekly). A request that drops is retried once; if it still fails the image area stays blank (not saved, so the next visit tries again) instead of showing a broken icon.
- Never saved: `/cgi-bin/` (search, ratings), social and pinterest images. Offline search/ratings show the offline page, which lists saved recipes.
- New build => new `sw.js` => the installed app (home screen) shows an "update available" banner with a Refresh button. Ordinary browser tabs don't; they pick the new version up on the next visit.
- The installed app has no browser toolbar, so on every page except the home page it shows a "‹ Back" bar at the top (`assets/pwa.js`, installed app only).

## Files
`manifest.webmanifest`, `sw.js` (Liquid-generated), `assets/pwa.js`, `offline.html`, `assets/icons/*`, plus edits in `_includes/head.html`, `header.html`, `footer.html`.

## Switching it off
Put `pwa: false` in `_config.yml` and rebuild. The page tags disappear and `sw.js` becomes a kill switch: installed copies unregister themselves and delete their caches the next time they check.

## Testing
- Service workers need https or localhost. `http://thebarspoon.local:8080` will NOT register one. Use `http://localhost:8080`, or test on the live site.
- Automated browser test (Chromium via Playwright, uses a stand-in site, no server needed):
  `ROOT=$PWD node test/pwa/run.js`
- Real check: Chrome DevTools → Application → Manifest / Service Workers; tick "Offline" and reload a recipe.

## Deploy checklist
1. Commit and push, then the usual server pull + build.
2. Apache must serve `.webmanifest` as `application/manifest+json` (add `AddType application/manifest+json .webmanifest` if not) and `sw.js` as JavaScript; don't give `sw.js` a long cache lifetime.
3. `curl -sI https://thebarspoon.com/sw.js https://thebarspoon.com/manifest.webmanifest` to check.

## Offline search
- `bin/make_search_index.pl` writes `search-index.json` (about 410 KB, 110 KB compressed) from `recipe_processed/`. `build_cocktails.pl` runs it after `add_2x.pl` and before Jekyll. On the Mac run it by hand before a local build: `perl bin/make_search_index.pl`. The file is generated and gitignored.
- `/offline-search/` + `assets/offline-search.js` search that file in the browser with the same scoring as `cocktail_search.cgi` (title 20 / spirit and category 15 / description 5 / recipe text 1-3, every word must match, "quoted phrases", accents ignored).
- With signal, searches go to the server as before. With no signal (or no answer in 8 seconds) the service worker sends the search to `/offline-search/?q=...`.
- If you change the scoring in `common_search.pl`, change `offline-search.js` too: `node test/pwa/search_parity.js` compares the two on every recipe and a list of queries.
