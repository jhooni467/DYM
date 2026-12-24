#!/usr/bin/env python3
"""Apply narrowly scoped Godot 4.8 CI fixes to the extracted DYM source."""
from pathlib import Path
import sys

if len(sys.argv) != 2:
    raise SystemExit("usage: apply_dym_ci_fixes.py PROJECT_DIR")

root = Path(sys.argv[1]).resolve()

def replace_once(relative: str, old: str, new: str) -> None:
    path = root / relative
    if not path.is_file():
        raise SystemExit(f"Missing expected source file: {relative}")
    source = path.read_text(encoding="utf-8")
    count = source.count(old)
    if count == 0:
        if new in source:
            return
        raise SystemExit(f"Expected code not found in {relative}: {old!r}")
    if count != 1:
        raise SystemExit(f"Expected exactly one match in {relative}, found {count}")
    path.write_text(source.replace(old, new, 1), encoding="utf-8")

replace_once("scripts/Editor/TimelineView.gd",
             "func note_at(pos: Vector2):",
             "func note_at(pos: Vector2) -> Variant:")
replace_once("scripts/Editor/TimelineView.gd",
             "    var hit = note_at(pos)",
             "    var hit: Variant = note_at(pos)")
replace_once("scripts/Storage/Store.gd",
             "func get_level(id: String):",
             "func get_level(id: String) -> Variant:")
replace_once("scripts/Storage/Store.gd",
             "    var l = get_level(id)",
             "    var l: Variant = get_level(id)")
# These two corrections are specific to the 0.3.0 source layout.
# The legacy 0.2.0 bundle does not contain these exact expressions, so skip
# them when absent instead of breaking the older build pipeline.
def replace_if_present(relative: str, old: str, new: str) -> None:
    path = root / relative
    if not path.is_file():
        print(f"Skipping version-specific fix; file not present: {relative}")
        return
    source = path.read_text(encoding="utf-8")
    if old not in source:
        if new in source:
            print(f"Already applied: {relative}")
        else:
            print(f"Skipping version-specific fix; expression not present: {relative}")
        return
    replace_once(relative, old, new)

replace_if_present("scripts/UI/DUI.gd",
                   "    var l := wrap(lbl(text, 16))",
                   "    var l := DUI.wrap(lbl(text, 16))")
replace_if_present("scripts/Core/Settings.gd",
                   '        var v = c.get_value("s", k, get(k))',
                   '        var v: Variant = c.get_value("s", k, get(k))')

changelog = root / "CHANGELOG.md"
entry = """## Godot 4.8 CI fixes

Godot's first headless import identified nullable-result inference in
TimelineView.note_at() and Store.get_level(). Their return values and receivers
are now explicitly typed as Variant. The CI validation runs the full project in
editor context so project autoloads (Settings, Store, Music) are available.
The Android APK is published only after project validation and export succeed.

"""
text = changelog.read_text(encoding="utf-8")
if "## Godot 4.8 CI fixes" not in text:
    marker = "## Changes in 0.1.2\n"
    if marker not in text:
        raise SystemExit("Could not find changelog insertion point.")
    changelog.write_text(text.replace(marker, entry + marker, 1), encoding="utf-8")

print("DYM CI fixes applied.")
