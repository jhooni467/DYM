#!/usr/bin/env python3
"""Apply narrowly scoped Godot 4.8 parser fixes to the DYM 0.4.0 source."""
from pathlib import Path
import re
import sys

if len(sys.argv) != 2:
    raise SystemExit("usage: fix_dym_040.py PROJECT_DIR")

root = Path(sys.argv[1]).resolve()
settings = root / "scripts/Core/Settings.gd"
dui = root / "scripts/UI/DUI.gd"

for required in (settings, dui):
    if not required.is_file():
        raise SystemExit(f"Missing required DYM source file: {required.relative_to(root)}")

source = settings.read_text(encoding="utf-8")
pattern = re.compile(
    r'(?m)^(?P<indent>[ \t]*)var[ \t]+v[ \t]*=[ \t]*c\.get_value\("s",[ \t]*k,[ \t]*get\(k\)\)[ \t]*$'
)
source, count = pattern.subn(
    lambda m: f'{m.group("indent")}var v: Variant = c.get_value("s", k, get(k))',
    source,
)
if count > 1:
    raise SystemExit(f"Unexpected number of Settings.gd type fixes: {count}")
if count == 0 and 'var v: Variant = c.get_value("s", k, get(k))' not in source:
    raise SystemExit("Could not locate the ConfigFile value declaration in Settings.gd")
settings.write_text(source, encoding="utf-8")

source = dui.read_text(encoding="utf-8")
decl_old = "static func wrap(l: Label) -> Label:"
decl_new = "static func wrap_label(l: Label) -> Label:"
if decl_old in source:
    if source.count(decl_old) != 1:
        raise SystemExit("Unexpected duplicate DUI.wrap declarations")
    source = source.replace(decl_old, decl_new)
elif decl_new not in source:
    raise SystemExit("Could not locate DUI's Label wrapping helper")

# Rename all class-qualified calls throughout the project as well. The old
# name collides with GDScript's global wrap() function in this project context.
renamed_calls = 0
for path in root.rglob("*.gd"):
    text = path.read_text(encoding="utf-8")
    updated = text.replace("DUI.wrap(", "DUI.wrap_label(")
    if updated != text:
        path.write_text(updated, encoding="utf-8")
        renamed_calls += text.count("DUI.wrap(")

print(
    "DYM 0.4.0 CI fixes applied: "
    f"{count} explicit Variant type fix(es), "
    f"{renamed_calls} DUI.wrap call(s) renamed to DUI.wrap_label."
)
