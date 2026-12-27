#!/usr/bin/env python3
"""Generate PORT_LEDGER.md: every JS function in v2.9 mapped 1:1 to Swift."""
import re, pathlib
root = pathlib.Path(__file__).resolve().parent.parent
html = (root.parent / "sky-bounty-publish/index.html").read_text()
js = re.findall(r"<script[^>]*>(.*?)</script>", html, re.S)[1]
lines = js.splitlines()

# section banners
sections = []
for i, l in enumerate(lines):
    m = re.match(r"/\* =+ (.+?) =+ \*/", l)
    if m: sections.append((i, m.group(1).strip()))
def section_of(idx):
    cur = "data"
    for i, name in sections:
        if i <= idx: cur = name
    return cur

STAGE1 = {"rand","smoothstep","vnoise","homeRegion","regionWeights","regionAt",
 "baseHeightAt","heightAt","deformAt","scorchAt","biome","lerp","aiT","diff",
 "freeCap","rzT","assistT","realism","rankFor","jetDef","upgLevel","stats",
 "craterCells","cratersNear","updatePlayer","smoothDamp","losBlocked"}
GOLDEN = {"rand","vnoise","baseHeightAt","heightAt","regionAt","regionWeights",
 "deformAt","diff","realism","freeCap","stats","updatePlayer"}

out = []
out.append("# Sky Bounty native port — function ledger")
out.append("")
out.append("Source: `sky-bounty-publish/index.html` v2.9 game script (Three.js excluded).")
out.append("Rule: 1:1 mapping, same name/inputs/outputs/constants, no silent merges.")
out.append("Status: `stage1` = ported in Stage 1 checkpoint, `golden` = golden-tested,")
out.append("`pending` = later stage. Regenerate: `python3 tools/make_ledger.py`.")
out.append("")

# data tables
tables = re.findall(r"^var ([A-Z][A-Z_0-9]*)\s*=", js, re.M)
out.append(f"## Data tables ({len(tables)}) -> Swift Codable structs / bundled JSON")
out.append("")
for t in sorted(set(tables)):
    out.append(f"- `{t}` -> `DataTables.{t}` — pending (stage 3, values golden-checked stage 1)")
out.append("")

fns = []
for i, l in enumerate(lines):
    m = re.search(r"function\s+([A-Za-z_$][\w$]*)\s*\(([^)]*)\)", l)
    if m and not l.strip().startswith("//"):
        fns.append((i, m.group(1), m.group(2)))
# dedupe keep first
seen = {}
for i, n, a in fns:
    seen.setdefault(n, (i, a))

from collections import Counter, defaultdict
by_sec = defaultdict(list)
for n, (i, a) in seen.items():
    by_sec[section_of(i)].append((i, n, a))

total = len(seen)
s1 = sum(1 for n in seen if n in STAGE1)
out.append(f"## Functions: {total} total, {s1} stage-1 ported, {total-s1} pending")
out.append("")
for sec in [s for _, s in sections] + [s for s in by_sec if s not in [x for _, x in sections]]:
    items = sorted(by_sec.get(sec, []))
    if not items: continue
    out.append(f"### {sec} ({len(items)})")
    out.append("")
    out.append("| JS function | line | Swift counterpart | status |")
    out.append("|---|---|---|---|")
    for i, n, a in items:
        status = "stage1" if n in STAGE1 else "pending"
        if n in GOLDEN: status += "+golden"
        out.append(f"| `{n}({a})` | {i+1} | `Core.{n}` | {status} |")
    out.append("")

(root / "PORT_LEDGER.md").write_text("\n".join(out))
print(f"ledger: {total} functions, {s1} stage1, {len(set(tables))} data tables")
print(Counter(section_of(i) for i, a in seen.values()))
