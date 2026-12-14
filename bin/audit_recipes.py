#!/usr/bin/env python3
"""Read-only audit of the Barspoon recipes, categories and eras.  Changes nothing.

    python3 bin/audit_recipes.py           # prints a report
Needs PyYAML (python3 -c "import yaml").  Run from anywhere; it finds the repo from its own path.
"""
import collections, glob, os, re, sys
try:
    import yaml
except ImportError:
    sys.exit("PyYAML is needed: pip3 install pyyaml")

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
os.chdir(ROOT)
names = lambda d: {os.path.basename(x)[:-3] for x in glob.glob(d + "/*.md")}
cats, eras, spirits = names("_category"), names("_era"), names("_spirit")
L = lambda v: v if isinstance(v, list) else ([] if v in (None, "") else [x.strip() for x in str(v).split(",")])
iss = collections.defaultdict(list); titles = collections.defaultdict(list); n = 0

for f in sorted(glob.glob("recipe/*.md")):
    s = os.path.basename(f)[:-3]
    if s == "template":
        continue
    t = open(f, encoding="utf-8").read()
    m = re.match(r"---\n(.*?)\n---\n?(.*)", t, re.S)
    if not m:
        iss["no front matter"].append(s); continue
    try:
        fm = yaml.safe_load(m.group(1)) or {}
    except Exception as e:
        iss["YAML does not parse"].append(f"{s}: {str(e)[:60]}"); continue
    body = m.group(2); n += 1
    titles[str(fm.get("title")).lower().strip()].append(s)
    syrup = "syrup" in L(fm.get("categories"))
    for k in ("title", "description", "categories", "layout", "iconfile", "color"):
        if not fm.get(k): iss["missing " + k].append(s)
    for k in ("eras", "base_spirits"):
        if not fm.get(k) and not syrup: iss["missing %s (not a syrup)" % k].append(s)
    if fm.get("permalink") != f"/recipe/{s}/": iss["permalink is not /recipe/<file>/"].append(f"{s}: {fm.get('permalink')}")
    if fm.get("iconfile") != s: iss["iconfile differs from file name"].append(f"{s}: {fm.get('iconfile')}")
    st = fm.get("stars")
    if not isinstance(st, (int, float)) or isinstance(st, bool) or not 0 <= st <= 5 or (st * 2) % 1:
        iss["stars missing or odd"].append(f"{s}: {st!r}")
    for c in L(fm.get("categories")):
        if c not in cats: iss["category has no page"].append(f"{s}: {c}")
    for c in L(fm.get("eras")):
        if c not in eras: iss["era has no page"].append(f"{s}: {c}")
    if str(fm.get("youtube") or "").startswith("http"): iss["youtube is a URL, not an id"].append(s)
    d = str(fm.get("description") or "")
    if d and len(d) < 40: iss["very short description"].append(s)
    if d and not d.rstrip().endswith((".", "!", "?", '"')): iss["description lacks end punctuation"].append(s)
    if re.search(r"(?i)\b(\w+) \1\b", d + " " + str(fm.get("title"))): iss["repeated word in title/description"].append(s)
    if len(body.strip()) < 80: iss["almost empty recipe body"].append(s)
for k, v in titles.items():
    if len(v) > 1: iss["duplicate title"].append(f"{k}: {', '.join(v)}")
for c in sorted(cats):
    t = open(f"_category/{c}.md", encoding="utf-8").read()
    mm = re.search(r'^title:\s*"?(.*?)"?\s*$', t, re.M)
    if mm and re.search(r"(?i)\bcocktails? cocktails?\b", mm.group(1)): iss["doubled 'Cocktails' in category title"].append(c)
    if not any(c in L((yaml.safe_load(re.match(r'---\n(.*?)\n---', open(r, encoding='utf-8').read(), re.S).group(1)) or {}).get("categories")) for r in glob.glob("recipe/*.md")):
        iss["category with no recipes"].append(c)

print(f"Barspoon audit: {n} recipes, {len(cats)} categories, {len(eras)} eras\n")
if not iss: print("Nothing to report.")
for k, v in sorted(iss.items(), key=lambda x: -len(x[1])):
    print(f"{len(v):4}  {k}: " + "; ".join(v[:12]) + (f"; ... (+{len(v)-12})" if len(v) > 12 else ""))
