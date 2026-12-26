#!/usr/bin/env python3
"""Apply narrowly scoped Godot 4.8 parser fixes to DYM 0.4.0."""
from pathlib import Path
import sys

if len(sys.argv) != 2:
    raise SystemExit("usage: fix_dym_040.py PROJECT_DIR")
root = Path(sys.argv[1]).resolve()
settings = root / "scripts/Core/Settings.gd"
dui = root / "scripts/UI/DUI.gd"
if not settings.is_file() or not dui.is_file():
    raise SystemExit("Required DYM scripts are missing")

text = settings.read_text(encoding="utf-8")
for old in (
    'var v = c.get_value("s", k, get(k))',
    'var v := c.get_value("s", k, get(k))',
):
    text = text.replace(old, 'var v: Variant = c.get_value("s", k, get(k))')
if 'var v: Variant = c.get_value("s", k, get(k))' not in text:
    raise SystemExit("Could not fix ConfigFile.get_value() type in Settings.gd")
settings.write_text(text, encoding="utf-8")

text = dui.read_text(encoding="utf-8")
text = text.replace(
    "static func wrap_label(l: Label) -> Label:",
    "static func wrap(l: Label) -> Label:"
)
replacements = (
    ("var l := DUI.wrap(lbl(text, 16))",
     "var l: Label = lbl(text, 16)\n    l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART\n    l.size_flags_horizontal = Control.SIZE_EXPAND_FILL"),
    ("var l := wrap(lbl(text, 16))",
     "var l: Label = lbl(text, 16)\n    l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART\n    l.size_flags_horizontal = Control.SIZE_EXPAND_FILL"),
)
wrap_count = 0
for old, new in replacements:
    wrap_count += text.count(old)
    text = text.replace(old, new)
if wrap_count == 0 and "var l: Label = lbl(text, 16)" not in text:
    raise SystemExit("Could not locate the conflicting wrap(lbl(text, 16)) call in DUI.gd")
dui.write_text(text, encoding="utf-8")

restored = 0
for path in root.rglob("*.gd"):
    text = path.read_text(encoding="utf-8")
    restored += text.count("DUI.wrap_label(")
    updated = text.replace("DUI.wrap_label(", "DUI.wrap(")
    if updated != text:
        path.write_text(updated, encoding="utf-8")

print("DYM 0.4.0 compatibility fixes applied:",
      "Settings.gd Variant type set;",
      wrap_count, "internal Label-wrap call(s) inlined;",
      restored, "external helper call(s) restored.")
