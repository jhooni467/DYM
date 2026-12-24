#!/usr/bin/env python3
"""Static structure checks for DYM's scrollable UI; does not simulate Android touch input."""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]

def read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")

swipe = read("scripts/UI/SwipeScroll.gd")
dui = read("scripts/UI/DUI.gd")
creator = read("scripts/UI/CreatorPage.gd")
levels = read("scripts/UI/LevelsPage.gd")
settings = read("scripts/UI/SettingsPanel.gd")
wizard = read("scripts/UI/WizardPanel.gd")
online = read("scripts/UI/OnlinePage.gd")
visual = read("scripts/Editor/VisualEditor.gd")
tiles = read("scripts/Editor/TilesEditor.gd")

checks = {
    "vertical scrolling explicitly enabled": "vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO" in swipe,
    "horizontal scrolling disabled": "horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED" in swipe,
    "short touch deadzone": "scroll_deadzone = 9" in swipe,
    "focused fields follow into view": "follow_focus = true" in swipe,
    "dynamic controls are watched": "child_entered_tree.connect(_adopt_later)" in swipe,
    "page helper uses SwipeScroll": "var sc := SwipeScroll.new()" in dui and "static func scroll_page" in dui,
    "dialogs use SwipeScroll": "static func modal" in dui and "var sc := SwipeScroll.new()" in dui,
    "Creator page is scrollable": "DUI.scroll_page(self)" in creator,
    "Levels page is scrollable": "DUI.scroll_page(self)" in levels,
    "Settings page is scrollable": "DUI.scroll_page(_root" in settings,
    "New Level page is scrollable": "DUI.scroll_page(self" in wizard,
    "Online page is scrollable": "var sc := SwipeScroll.new()" in online,
    "Visual Editor property sheet is scrollable": "var sc := SwipeScroll.new()" in visual,
    "Notes editor toolbar has isolated scroll area": "var tool_scroll := SwipeScroll.new()" in tiles and "tool_scroll.add_child(bar)" in tiles,
    "note timeline remains outside toolbar scroller": tiles.index("tool_scroll.add_child(bar)") < tiles.index("tl = TimelineView.new()") < tiles.index("notes_box.add_child(tl)"),
}

for label, ok in checks.items():
    print(("PASS" if ok else "FAIL") + "  " + label)

if not all(checks.values()):
    raise SystemExit(1)
print(f"{len(checks)}/{len(checks)} structural checks passed (touch behavior still needs Godot/Android testing).")
