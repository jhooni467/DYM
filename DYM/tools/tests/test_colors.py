"""Level colour separation (shipped LevelColors + VisualEvents + NoteArt drawing): a red/blue level
must not produce any other hue in notes, holds or feedback."""
import colorsys
from loadgd import load
ns = load("LevelColors", "VisualEvents", "NoteArt")
L, V, N = ns["LevelColors"], ns["VisualEvents"], ns["NoteArt"]
Arr, Dict, Color, R2, V2 = ns["Arr"], ns["Dict"], ns["Color"], ns["Rect2"], ns["Vector2"]
fails = 0
def check(name, ok, info=""):
    global fails
    print(("PASS  " if ok else "FAIL  ") + name + (f"  [{info}]" if info else ""))
    fails += 0 if ok else 1

def hues(ctrl):
    """every saturated colour handed to the canvas"""
    out = []
    def add(c):
        if c.a > 0.02:
            h, s, v = colorsys.rgb_to_hsv(c.r, c.g, c.b)
            if s > 0.15 and v > 0.08: out.append(h * 360)
    for op in ctrl.ops:
        for x in op[1:]:
            if isinstance(x, Color): add(x)
        if op[0] == "sb":
            sb = op[1]; add(sb.bg_color)
            if sb.border > 0: add(sb.border_color)
            if sb.shadow_size > 0: add(sb.shadow_color)
    return out
def red_or_blue(h): return h < 20 or h > 340 or 205 < h < 260

level = Dict({"skin": "", "colors": Dict({"bg": "100008", "lane": "30101a", "line": "ff2020", "note": "ff2020", "long": "2040ff", "hit": ""})})
pal = L.palette(L.hex_of(level, "classic"))
check("hit and hold feedback follow the level's note colours", (pal["fx"].r, pal["fx_long"].b) == (1.0, 1.0) and pal["fx"].g < 0.2)
bad = []
for tap in N.TAP_STYLES:
    for state in (0, 1, 2, 3):
        c = ns["Control"](); N.draw_tap(c, R2(0, 0, 90, 70), tap, pal, state); bad += [h for h in hues(c) if not red_or_blue(h)]
    for lng in N.LONG_STYLES:
        for state in (0, 1, 2, 3):
            c = ns["Control"](); N.draw_long(c, R2(0, 0, 90, 300), 70.0, lng, pal, state, 0.4, 40.0, tap); bad += [h for h in hues(c) if not red_or_blue(h)]
check("all 5 tap x 6 long designs x 4 states draw only red / blue hues", not bad, f"foreign hues: {sorted(set(round(h) for h in bad))[:8]}" if bad else "")
own = L.palette(L.hex_of(Dict({"colors": Dict({"hit": "ffff00"})}), "neutral"))
check("an explicit hit-effect colour is used when the creator sets one", own["custom_hit"] and own["fx"].r == 1.0 and own["fx"].b == 0.0)
ev = Arr([])
e = V.add(ev, "color", 0.0); e["target"] = "note"; e["color"] = "0000ff"; e["fade_in"] = 0.0
p = V.palette(pal, V.active(ev, 1.0, 0.0, 0.5, 60.0))
check("after a colour event, feedback follows the new note colour", p["fx"].b == 1.0 and p["fx"].r == 0.0)
e["target"] = "hit"
p = V.palette(pal, V.active(ev, 1.0, 0.0, 0.5, 60.0))
check("a colour event can target the hit effects only", p["fx"].b == 1.0 and p["note"].r == 1.0)
new = L.for_new("classic")
check("a new level does not inherit the lime app palette", new == L.PRESETS["neutral"])
check("a default the user chose is respected", L.for_new("ocean") == L.PRESETS["ocean"])
old = Dict({"skin": "mono"})
check("old levels keep their palette surfaces", L.hex_of(old, "classic")["bg"] == "ffffff")
raise SystemExit(1 if fails else 0)
