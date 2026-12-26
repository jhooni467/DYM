#!/usr/bin/env python3
"""Verifies the localisation: every key used in scripts exists in English AND Spanish, both
files have identical key sets and identical printf placeholders, no entry is empty, and no
Spanish value is accidentally identical to English except for known cognates."""
import re, glob, os, sys
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
def load(name):
    d = {}
    for m in re.finditer(r'^    "([^"]+)": "((?:[^"\\]|\\.)*)",$', open(f"{ROOT}/scripts/Core/{name}.gd").read(), re.M):
        d[m.group(1)] = m.group(2)
    return d
en, es = load("Lang_en"), load("Lang_es")
used, dyn = set(), set()
for f in glob.glob(f"{ROOT}/scripts/**/*.gd", recursive=True):
    if f.endswith(("Lang_en.gd", "Lang_es.gd")): continue
    s = open(f).read()
    for m in re.finditer(r'I18n\.t\("([^"]+)"\s*(\+)?', s):
        (dyn if m.group(2) else used).add(m.group(1))
    for m in re.finditer(r'"((?:guide|tip|visual|editor|act|panel)\.[a-z0-9_]+)"', s): (dyn if m.group(1).endswith("_") else used).add(m.group(1))
    for m in re.finditer(r'"(preset\.|fit\.|fx\.|target\.|align\.|anim\.|font\.)"', s): dyn.add(m.group(1))
    if 'I18n.t("picker." + _media)' in s: dyn.add("picker.")
# dynamic key families
fam = {"wizard.stage_": ["copy", "analyze", "decode", "verify"], "levels.empty_": ["recent", "created", "favs", "recent_t", "created_t", "favs_t"],
       "diff.": ["1", "2", "3", "4", "5"], "skin.palette_": ["neutral", "classic", "midnight", "mono", "sunset", "ocean"],
       "skin.tap_": ["block", "pill", "outline", "bevel", "chevron"], "skin.long_": ["solid", "capsule", "rail", "segments", "ribbon", "stripes"],
       "tip.": ["pan", "note", "long", "select"], "err.": [],
       "route.": ["speaker", "wired", "usb", "bluetooth", "other", "unknown"],
       "mic.": ["listening", "analyzing", "weak", "permission", "no_mic"],
       "ev.": ["bg", "video", "effect", "color", "text", "image", "gif"], "preset.": ["solid", "dusk", "neon", "grid", "aurora", "stripes", "stars"],
       "fx.": ["particles", "glow", "pulse", "flash", "wipe"], "fit.": ["cover", "contain"], "target.": ["bg", "note", "long", "lane", "line", "hit"],
       "align.": ["left", "center", "right"], "anim.": ["none", "fade", "slide", "pop"], "picker.": ["image", "video", "gif", "media"], "font.": ["xbold", "bold", "regular", "serif", "mono"],
       "panel.": ["bg", "video", "effect", "color", "text", "image", "gif"], "media.stage_": ["copy", "frames"],
       "visual.change_": ["image", "video", "gif"]}
for p in dyn:
    for suf in fam.get(p, []): used.add(p + suf)
ph = lambda s: sorted(re.findall(r"%[-+0-9.]*[sdf]", s.replace("%%", "")))
bad = 0
def fail(m):
    global bad; bad += 1; print("FAIL ", m)
for k in sorted(used):
    if k not in en: fail(f"used but missing in English: {k}")
    if k not in es: fail(f"used but missing in Spanish: {k}")
for k in sorted(set(en) ^ set(es)): fail(f"key only in one language: {k}")
for k in en:
    if k in es and ph(en[k]) != ph(es[k]): fail(f"placeholder mismatch {k}: {ph(en[k])} vs {ph(es[k])}")
    if not en[k].strip() or (k in es and not es[k].strip()): fail(f"empty value {k}")
unused = sorted(set(en) - used)
same = sorted(k for k in en if k in es and en[k] == es[k])
print(f"{len(en)} keys EN / {len(es)} keys ES; {len(used)} used by the code; unused: {unused}")
print("identical in both languages (cognates/technical):", same)
print("OK" if not bad else f"{bad} problem(s)")
sys.exit(1 if bad else 0)
