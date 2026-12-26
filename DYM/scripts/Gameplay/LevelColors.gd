class_name LevelColors
extends RefCounted
## The ONE source of colours inside a level (portable, unit-tested). Application UI colours (DUI)
## are never used for notes, effects or feedback.
##   level["colors"] = {bg, lane, line, note, long, hit}  hex strings; hit "" = follow the notes.
## Levels without "colors" use their palette preset (level["skin"], else the default in Settings).

const KEYS := ["bg", "lane", "line", "note", "long", "hit"]
const PRESETS := {
    "neutral": {"bg": "14161d", "lane": "2a2e3a", "line": "eef0f6", "note": "ffffff", "long": "8fa6ff", "hit": ""},
    "classic": {"bg": "eaf9d6", "lane": "cfe597", "line": "a6cf3a", "note": "151815", "long": "2b3a12", "hit": ""},
    "midnight": {"bg": "0f120e", "lane": "2a3326", "line": "f2f8e6", "note": "b4d84a", "long": "7fb02a", "hit": ""},
    "mono": {"bg": "ffffff", "lane": "dddddd", "line": "111111", "note": "111111", "long": "444444", "hit": ""},
    "sunset": {"bg": "2a1533", "lane": "4a2650", "line": "ffd9a0", "note": "ffb45e", "long": "ff5e86", "hit": ""},
    "ocean": {"bg": "061c2e", "lane": "12354f", "line": "d8f3ff", "note": "4fd8ff", "long": "3a7bff", "hit": ""},
}

## Colours for a new level: the default chosen in Settings, or "neutral" when it was never changed
## from the lime-based factory value - a new level must not inherit the app's colours.
static func for_new(default_preset: String) -> Dictionary:
    var name := default_preset if PRESETS.has(default_preset) and default_preset != "classic" else "neutral"
    return PRESETS[name].duplicate()

static func hex_of(level: Dictionary, default_preset: String) -> Dictionary:
    var custom = level.get("colors", null)
    var skin: String = str(level.get("skin", ""))
    var name := skin if PRESETS.has(skin) else (default_preset if PRESETS.has(default_preset) else "neutral")
    var out: Dictionary = PRESETS[name].duplicate()
    if custom != null and not custom.is_empty():
        for k in KEYS:
            if custom.has(k):
                out[k] = str(custom[k])
    return out

## Hex strings -> drawing palette. fx / fx_long = hit and hold feedback colours.
static func palette(hex: Dictionary) -> Dictionary:
    var note := Color(str(hex["note"]))
    var long := Color(str(hex["long"]))
    var own: bool = str(hex.get("hit", "")) != ""
    var out := {"bg": Color(str(hex["bg"])), "lane": Color(str(hex["lane"])), "line": Color(str(hex["line"])), "note": note, "long": long, "fx": note, "fx_long": long, "custom_hit": own}
    if own:
        out["fx"] = Color(str(hex["hit"]))
        out["fx_long"] = out["fx"]
    return out

static func presets_as_palettes() -> Dictionary:
    var out := {}
    for k in PRESETS.keys():
        out[k] = palette(PRESETS[k])
    return out
