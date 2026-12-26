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
    raise SystemExit("Required DYM source files are missing")

# Explicitly type ConfigFile.get_value(), which returns Variant.
lines = settings.read_text(encoding="utf-8").splitlines()
fixed_settings = 0
for index, line in enumerate(lines):
    stripped = line.strip()
    if stripped in (
        'var v = c.get_value("s", k, get(k))',
        'var v := c.get_value("s", k, get(k))',
    ):
        indent = line[:len(line) - len(line.lstrip())]
        lines[index] = indent + 'var v: Variant = c.get_value("s", k, get(k))'
        fixed_settings += 1
if fixed_settings > 1:
    raise SystemExit(f"Unexpected number of Settings.gd fixes: {fixed_settings}")
if fixed_settings == 0 and not any(
    line.strip() == 'var v: Variant = c.get_value("s", k, get(k))' for line in lines
):
    raise SystemExit("Could not locate ConfigFile.get_value() declaration in Settings.gd")
settings.write_text("\n".join(lines) + "\n", encoding="utf-8")

# Keep the original public DUI.wrap helper and its external callers intact.
# Inline only its problematic self-call inside DUI.gd, preserving exact indentation.
lines = dui.read_text(encoding="utf-8").splitlines()
fixed_wrap = 0
for index, line in enumerate(lines):
    stripped = line.strip()
    if stripped in (
        "var l := DUI.wrap(lbl(text, 16))",
        "var l := wrap(lbl(text, 16))",
    ):
        indent = line[:len(line) - len(line.lstrip())]
        lines[index:index + 1] = [
            indent + "var l: Label = lbl(text, 16)",
            indent + "l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART",
            indent + "l.size_flags_horizontal = Control.SIZE_EXPAND_FILL",
        ]
        fixed_wrap += 1
        break
if fixed_wrap == 0 and not any(
    line.strip() == "var l: Label = lbl(text, 16)" for line in lines
):
    raise SystemExit("Could not locate conflicting Label wrap call in DUI.gd")
source = "\n".join(lines) + "\n"
source = source.replace(
    "static func wrap_label(l: Label) -> Label:",
    "static func wrap(l: Label) -> Label:"
)
dui.write_text(source, encoding="utf-8")

# Restore any call sites changed by the earlier CI-only experiment.
restored = 0
for path in root.rglob("*.gd"):
    text = path.read_text(encoding="utf-8")
    restored += text.count("DUI.wrap_label(")
    updated = text.replace("DUI.wrap_label(", "DUI.wrap(")
    if updated != text:
        path.write_text(updated, encoding="utf-8")

print(
    "DYM 0.4.0 compatibility fixes applied:",
    fixed_settings, "Settings.gd type fix(es);",
    fixed_wrap, "DUI.gd internal call fix(es);",
    restored, "helper call(s) restored."
)
