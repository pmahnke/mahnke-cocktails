// Checks that the offline search (assets/offline-search.js + search-index.json) gives the same
// recipes, scores and order as the live Perl search (cocktail_search.cgi) on the real recipes.
//   node test/pwa/search_parity.js          (needs perl and ../transitionelement-cgi-bin)
const { execFileSync } = require('child_process');
const fs = require('fs');
const os = require('os');
const path = require('path');

const ROOT = process.env.ROOT || path.join(__dirname, '..', '..');
const SHARED = process.env.SHARED || path.join(ROOT, '..', 'transitionelement-cgi-bin');
const search = require(path.join(ROOT, 'assets', 'offline-search.js'));

const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'parity-'));
const indexFile = path.join(tmp, 'search-index.json');
execFileSync('perl', [path.join(ROOT, 'bin', 'make_search_index.pl'), '--out', indexFile, '--shared', SHARED], { stdio: 'pipe' });
const index = JSON.parse(fs.readFileSync(indexFile, 'utf8'));
const prepared = search.prepare(index);

const PERL = `
use strict; use warnings; use utf8; use JSON::PP;
my ($shared, $dir, @queries) = @ARGV;
require "$shared/common_search.pl";
binmode STDOUT, ':utf8';
my %out;
for my $raw (@queries) {
  utf8::decode($raw);
  my $q = main::search_parse_query($raw);
  my @r = main::search_posts(query => $q, dir => $dir, exclude => qr/template\\.md\\z/,
     url_fn => sub { my ($m,$p)=@_; my $pl = main::_meta_str($m->{permalink}); return ($pl,0) if length $pl; my ($n)=$p=~m{([^/]+?)\\.[^./]+\$}; return ("/recipe/$n/",0) },
     sort_fn => sub { my $sa = main::_meta_str($_[0]{meta}{stars}); my $sb = main::_meta_str($_[1]{meta}{stars});
        $sa = $sa =~ /^\\d(?:\\.\\d+)?\$/ ? $sa+0 : 0; $sb = $sb =~ /^\\d(?:\\.\\d+)?\$/ ? $sb+0 : 0;
        $_[1]{score} <=> $_[0]{score} || $sb <=> $sa || $_[0]{title} cmp $_[1]{title} });
  $out{$raw} = [ map { [$_->{url}, $_->{score}] } @r ];
}
print JSON::PP->new->canonical->encode(\\%out);
`;

const queries = [
  'rum', 'gin', 'tequila', 'mezcal', 'bourbon', 'rye whiskey', 'lime juice', 'gin lime', 'campari', 'vermouth',
  'amaro', 'chartreuse', 'bitters', 'angostura', 'egg white', '"egg white"', '"simple syrup"', 'tiki', 'sour',
  'old fashioned', 'negroni', 'whisky sour', 'cafe', 'café', 'ginger', 'mint', 'pisco', 'absinthe', 'cherry',
  'x', 'zzzzqq', 'rum -', "o'", 'whiskey "lemon juice"', 'Rhum Agricole', 'daiquiri', 'martini', 'highball'
];
const perl = JSON.parse(execFileSync('perl', ['-e', PERL, SHARED, path.join(ROOT, 'recipe_processed'), ...queries], { maxBuffer: 1 << 26 }).toString('utf8'));

let pass = 0, fail = 0;
for (const q of queries) {
  const js = search.search(prepared, q).map(r => [r.r.u, r.score]);
  const pl = perl[q];
  const same = js.length === pl.length && js.every((r, i) => r[0] === pl[i][0] && Math.abs(r[1] - pl[i][1]) < 1e-9);
  // Known difference: the Perl reads the 1x, 1.5x, 2x and 3x amount cells, so an ingredient written
  // in the amount column ("1 egg white") counts four times there. The recipes must still be the same.
  const AMOUNT_WORDS = ['egg white', '"egg white"'];
  const sameSet = js.length === pl.length && js.every(r => pl.some(p => p[0] === r[0]));
  if (same || (AMOUNT_WORDS.includes(q) && sameSet)) pass++; else {
    fail++;
    console.log(`DIFF  "${q}": perl ${pl.length} results, js ${js.length}`);
    for (let i = 0; i < Math.max(js.length, pl.length); i++) {
      const a = pl[i], b = js[i];
      if (!a || !b || a[0] !== b[0] || Math.abs(a[1] - b[1]) > 1e-9) { console.log('      first difference at #' + (i + 1) + ': perl', JSON.stringify(a), 'js', JSON.stringify(b)); break; }
    }
  }
}
console.log(`\n${pass} of ${queries.length} queries match the Perl search`);
fs.rmSync(tmp, { recursive: true, force: true });
process.exit(fail ? 1 : 0);
