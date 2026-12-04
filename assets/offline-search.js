/*
 * offline-search.js - searches search-index.json in the browser (the /offline-search/ page).
 *
 * The scoring is a copy of the live search (transitionelement-cgi-bin/common_search.pl, used by
 * cocktail_search.cgi), so the same words give the same order offline: title 20 / base spirit
 * and category 15 / description and excerpt 5 / recipe text 1-3, a whole word scores more than part
 * of a word, every word must match, "quoted phrases" work, ties go to the higher star rating then
 * the name. test/pwa/search_parity.js checks this against the Perl on the real recipes.
 */
(function (root) {
  'use strict';

  var MAX_TERMS = 8;
  var PAGE_SIZE = 25;
  var LETTER = /[\p{L}\p{N}]/u;

  // lower-case, no accents, straight quotes
  function fold(s) {
    s = (s == null ? '' : String(s)).replace(/[‘’]/g, "'");
    return s.normalize('NFD').replace(/\p{M}/gu, '').toLowerCase();
  }
  // same, but one character in gives one character out, so positions line up with the original
  function foldChars(s) {
    var out = '';
    Array.from(s).forEach(function (ch) {
      var c = fold(ch);
      out += c.length ? c.charAt(0) : ' ';
    });
    return out;
  }
  // only letters, digits, ' and -
  function plain(s) {
    return fold(s).replace(/[^\p{L}\p{N}'\s-]+/gu, ' ').replace(/\s+/g, ' ');
  }

  function parseQuery(raw) {
    raw = String(raw == null ? '' : raw).slice(0, 200)
      .replace(/[‘’]/g, "'").replace(/[“”]/g, '"');
    var words = function (s) {
      return s.replace(/[^\p{L}\p{N}\s'-]/gu, ' ').replace(/\s+/g, ' ').replace(/^ | $/g, '');
    };
    var phrases = [], terms = [], shown = [], m;
    var re = /"([^"]*)"/g;
    while ((m = re.exec(raw)) !== null) {
      var p = words(m[1]);
      if (p.length < 2) continue;
      phrases.push(fold(p));
      shown.push('"' + p + '"');
    }
    var rest = raw.replace(/"[^"]*"/g, ' ').replace(/"/g, ' ');
    words(rest).split(' ').forEach(function (w) {
      w = w.replace(/^[-']+|[-']+$/g, '');
      if (w.length < 2) return;
      terms.push(fold(w));
      shown.push(w);
    });
    var seen = {};
    var keep = function (a) { return a.filter(function (x) { if (seen[x]) return false; seen[x] = 1; return true; }).slice(0, MAX_TERMS); };
    terms = keep(terms);
    phrases = keep(phrases);
    return { terms: terms, phrases: phrases, display: shown.join(' ') };
  }

  function needWords(q) {
    var seen = {}, out = [];
    q.terms.concat([].concat.apply([], q.phrases.map(function (p) { return p.split(' '); }))).forEach(function (w) {
      if (!seen[w]) { seen[w] = 1; out.push(w); }
    });
    return out;
  }

  // how often n appears in f as a whole word (no lookbehind: older iPhones lack it)
  function wordCount(f, n) {
    var count = 0, from = 0, i;
    while ((i = f.indexOf(n, from)) >= 0) {
      var before = i > 0 ? f.charAt(i - 1) : '';
      var after = f.charAt(i + n.length);
      if (!(before && LETTER.test(before)) && !(after && LETTER.test(after))) count++;
      from = i + n.length;
    }
    return count;
  }
  function fieldScore(f, n, word, sub) {
    if (!f) return 0;
    if (wordCount(f, n) > 0) return word;
    return f.indexOf(n) >= 0 ? sub : 0;
  }

  // Prepare the index once: the folded text of each recipe
  function prepare(index) {
    return index.map(function (r) {
      return {
        r: r,
        title: plain(r.t),
        tags: plain(r.g),
        summary: plain((r.d || '') + ' ' + (r.x || '')),
        body: plain(r.b),
        flat: fold([r.t, r.g, r.d, r.x, r.b].join(' '))
      };
    });
  }

  function search(prepared, query) {
    var q = typeof query === 'string' ? parseQuery(query) : query;
    var need = q.terms.concat(q.phrases);
    var words = needWords(q);
    if (!need.length) return [];
    var results = [];
    prepared.forEach(function (p) {
      for (var i = 0; i < words.length; i++) if (p.flat.indexOf(words[i]) < 0) return;
      var score = 0;
      for (var k = 0; k < need.length; k++) {
        var n = need[k];
        var s = fieldScore(p.title, n, 20, 10) + fieldScore(p.tags, n, 15, 7) + fieldScore(p.summary, n, 5, 2);
        if (p.body) {
          var c = wordCount(p.body, n);
          if (c) s += 2 + 0.5 * (c > 5 ? 4 : c - 1);
          else if (p.body.indexOf(n) >= 0) s += 1;
        }
        if (s <= 0) return;
        score += s;
      }
      results.push({ r: p.r, score: score });
    });
    results.sort(function (a, b) {
      return (b.score - a.score) || ((b.r.s || 0) - (a.r.s || 0)) || (a.r.t < b.r.t ? -1 : a.r.t > b.r.t ? 1 : 0);
    });
    return results;
  }

  // [[start, end], ...] of the search words in text
  function marks(text, q) {
    var f = foldChars(text), found = [];
    needWords(q).forEach(function (n) {
      var from = 0, p;
      while ((p = f.indexOf(n, from)) >= 0) { found.push([p, p + n.length]); from = p + n.length; }
    });
    found.sort(function (a, b) { return a[0] - b[0] || b[1] - a[1]; });
    var merged = [];
    found.forEach(function (m) {
      var last = merged[merged.length - 1];
      if (last && m[0] <= last[1]) { if (m[1] > last[1]) last[1] = m[1]; } else merged.push([m[0], m[1]]);
    });
    return merged;
  }

  var api = { parseQuery: parseQuery, prepare: prepare, search: search, marks: marks, fold: fold, PAGE_SIZE: PAGE_SIZE };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  else root.BarspoonSearch = api;

  /* ---- the page ---------------------------------------------------------------------- */
  if (typeof document === 'undefined') return;
  var box = document.getElementById('os-results');
  if (!box) return;

  var input = document.getElementById('os-q');
  var form = document.getElementById('os-form');
  var status = document.getElementById('os-status');
  var prepared = null, shown = PAGE_SIZE, lastQuery = '';

  function el(tag, cls, text) {
    var e = document.createElement(tag);
    if (cls) e.className = cls;
    if (text != null) e.textContent = text;
    return e;
  }
  function highlighted(parent, text, q) {
    var pos = 0;
    marks(text, q).forEach(function (m) {
      parent.appendChild(document.createTextNode(text.slice(pos, m[0])));
      parent.appendChild(el('mark', '', text.slice(m[0], m[1])));
      pos = m[1];
    });
    parent.appendChild(document.createTextNode(text.slice(pos)));
  }
  function describe(r) {
    var d = r.d;
    if (!d) { d = r.x || ''; if (d.length > 220) d = d.slice(0, 220) + '…'; }
    return d;
  }

  function show() {
    box.textContent = '';
    if (!prepared) return;
    var q = parseQuery(lastQuery);
    if (!q.terms.length && !q.phrases.length) { status.textContent = 'Type a spirit, an ingredient or a name.'; return; }
    var found = search(prepared, q);
    status.textContent = found.length
      ? found.length + (found.length === 1 ? ' recipe' : ' recipes') + ' for “' + q.display + '”'
      : 'No recipes match “' + q.display + '”.';
    if (!found.length) return;

    var table = el('table', 'home_table'), body = el('tbody');
    table.style.width = '100%';
    found.slice(0, shown).forEach(function (f) {
      var r = f.r, stars = r.s || 0;
      var tr = el('tr', 'home_table'), th = el('th', 'home_title'), a = el('a');
      a.href = r.u; highlighted(a, r.t, q); th.appendChild(a); tr.appendChild(th);
      var td = el('td', 'home_stars'), sr = el('div', 'star-rating', stars ? stars + ' ★' : '');
      sr.style.setProperty('--rating', stars);
      sr.setAttribute('aria-label', 'Rating: ' + stars + ' out of 5 stars');
      td.appendChild(sr); tr.appendChild(td); body.appendChild(tr);
      var tr2 = el('tr'), td2 = el('td'), p = el('p', 'text-sm text-gray-500');
      td2.colSpan = 2; highlighted(p, describe(r), q); td2.appendChild(p); tr2.appendChild(td2); body.appendChild(tr2);
    });
    table.appendChild(body);
    box.appendChild(table);
    if (found.length > shown) {
      var more = el('button', 'button', 'Show more');
      more.type = 'button';
      more.addEventListener('click', function () { shown += PAGE_SIZE; show(); });
      box.appendChild(more);
    }
  }

  function run(query, push) {
    lastQuery = query; shown = PAGE_SIZE;
    var link = document.getElementById('os-online-link');
    if (link) link.href = '/cgi-bin/cocktail_search.cgi?a=search&q=' + encodeURIComponent(query);
    if (push && window.history && history.replaceState) {
      history.replaceState(null, '', location.pathname + (query ? '?q=' + encodeURIComponent(query) : ''));
    }
    show();
  }

  form.addEventListener('submit', function (e) { e.preventDefault(); run(input.value, true); });

  var initial = new URLSearchParams(location.search).get('q') || '';
  input.value = initial;
  var online = document.getElementById('os-online');
  if (online) online.style.display = navigator.onLine ? '' : 'none';

  status.textContent = 'Loading the recipe list…';
  fetch(document.getElementById('os-script').getAttribute('data-index')).then(function (res) {
    if (!res.ok) throw new Error('index ' + res.status);
    return res.json();
  }).then(function (index) {
    prepared = prepare(index);
    run(initial, false);
    if (!initial) input.focus();
  }).catch(function () {
    status.textContent = "The recipe list isn't saved on this device yet. Open the app once while you are online and try again.";
  });
})(typeof self !== 'undefined' ? self : this);
