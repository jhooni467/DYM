class_name VisualEvents
extends RefCounted
## Data model of a level's visual events (portable, unit-tested). Stored in level["events"]; levels
## without the key simply have none, so old saves need no migration.
##
## Time is stored in BEATS like the notes (b = start, d = length, d <= 0 means "until the song ends").
## Everything on screen is a pure function of the song time: nothing is accumulated frame by frame,
## so seeking backwards, pausing and replaying always give the same picture. Events never touch notes.

const TYPES := ["bg", "video", "effect", "color", "text", "image"]
const EFFECTS := ["particles", "glow", "pulse", "flash", "wipe"]
const PRESETS := ["dusk", "neon", "grid", "aurora", "stripes", "stars"]
const TARGETS := ["bg", "note", "long", "lane", "line"]
const ANIMS := ["none", "fade", "slide", "pop"]
const MAX_EVENTS := 200
const ANIM_S := 0.35

static func make(type: String, id: int, beat: float) -> Dictionary:
    var e := {"id": id, "type": type, "b": beat, "d": 8.0, "layer": 0, "alpha": 1.0, "fade_in": 0.3, "fade_out": 0.3, "x": 0.0, "y": 0.0, "scale": 1.0}
    if type == "bg":
        e["preset"] = "dusk"
        e["asset"] = ""
        e["fit"] = "cover"
        e["d"] = 0.0
    elif type == "video":
        e["asset"] = ""
        e["fit"] = "cover"
        e["loop"] = true
    elif type == "effect":
        e["kind"] = "particles"
        e["color"] = "b4d84a"
        e["intensity"] = 0.6
    elif type == "color":
        e["target"] = "bg"
        e["color"] = "3b2a6e"
        e["fade_in"] = 1.0
        e["fade_out"] = 1.0
    elif type == "text":
        e["text"] = ""
        e["color"] = "ffffff"
        e["size"] = 34
        e["align"] = "center"
        e["x"] = 0.5
        e["y"] = 0.3
        e["anim_in"] = "pop"
        e["anim_out"] = "fade"
        e["d"] = 4.0
    elif type == "image":
        e["asset"] = ""
        e["x"] = 0.5
        e["y"] = 0.4
        e["scale"] = 0.5
        e["rot"] = 0.0
        e["front"] = true
    return e

## Turns loaded JSON into a safe event list: unknown types are dropped, values get the right type
## and missing values their default. The original level dictionary is not modified.
static func load_list(raw: Array) -> Array:
    var out: Array = []
    for r in raw:
        if not r.has("type") or not TYPES.has(str(r["type"])):
            continue
        var e := make(str(r["type"]), int(r.get("id", 0)), 0.0)
        for k in e.keys():
            if k == "type" or not r.has(k):
                continue
            if k == "id" or k == "layer" or k == "size":
                e[k] = int(r[k])
            elif k == "asset" or k == "preset" or k == "fit" or k == "kind" or k == "color" or k == "target" or k == "text" or k == "align" or k == "anim_in" or k == "anim_out":
                e[k] = str(r[k])
            elif k == "loop" or k == "front":
                e[k] = bool(r[k])
            else:
                e[k] = float(r[k])
        out.append(e)
        if out.size() >= MAX_EVENTS:
            break
    return out

static func next_id(events: Array) -> int:
    var m := 0
    for e in events:
        m = maxi(m, int(e["id"]))
    return m + 1

static func start_s(e: Dictionary, offset_s: float, spb: float) -> float:
    return offset_s + float(e["b"]) * spb

static func end_s(e: Dictionary, offset_s: float, spb: float, song_len: float) -> float:
    if float(e["d"]) <= 0.0:
        return maxf(song_len, start_s(e, offset_s, spb) + spb)
    return start_s(e, offset_s, spb) + float(e["d"]) * spb

## Fade envelope times opacity; 0 outside [start, end).
static func envelope(e: Dictionary, t: float, s: float, f: float) -> float:
    if t < s or t >= f:
        return 0.0
    var a := 1.0
    var fi: float = float(e["fade_in"])
    var fo: float = float(e["fade_out"])
    if fi > 0.0:
        a = minf(a, (t - s) / fi)
    if fo > 0.0:
        a = minf(a, (f - t) / fo)
    return clampf(a, 0.0, 1.0) * clampf(float(e["alpha"]), 0.0, 1.0)

static func _order(a: Dictionary, b: Dictionary) -> bool:
    if int(a["e"]["layer"]) != int(b["e"]["layer"]):
        return int(a["e"]["layer"]) < int(b["e"]["layer"])
    if float(a["start"]) != float(b["start"]):
        return float(a["start"]) < float(b["start"])
    return int(a["e"]["id"]) < int(b["e"]["id"])

## Events visible at time t, bottom layer first: [{e, a (opacity), age, left, start}].
static func active(events: Array, t: float, offset_s: float, spb: float, song_len: float) -> Array:
    var out: Array = []
    for e in events:
        var s := start_s(e, offset_s, spb)
        var f := end_s(e, offset_s, spb, song_len)
        if t >= s and t < f:
            out.append({"e": e, "a": envelope(e, t, s, f), "age": t - s, "left": f - t, "start": s})
    out.sort_custom(_order)
    return out

## The palette with the active color events blended in (their fades are the smooth transitions).
static func palette(base: Dictionary, act: Array) -> Dictionary:
    var out := base.duplicate()
    for item in act:
        var e: Dictionary = item["e"]
        if e["type"] != "color":
            continue
        var k: String = str(e["target"])
        if out.has(k):
            var to := Color(str(e["color"]))
            var from: Color = out[k]
            out[k] = from.lerp(Color(to.r, to.g, to.b, from.a), float(item["a"]))
    return out

## Entrance / exit animation of a text: {a, dy (pixels), scale}.
static func text_anim(e: Dictionary, age: float, left: float) -> Dictionary:
    var a := 1.0
    var dy := 0.0
    var sc := 1.0
    for side in range(2):
        var mode: String = str(e["anim_in"]) if side == 0 else str(e["anim_out"])
        var p: float = clampf((age if side == 0 else left) / ANIM_S, 0.0, 1.0)
        if mode == "fade":
            a *= p
        elif mode == "slide":
            a *= p
            dy += (1.0 - p) * (40.0 if side == 0 else -40.0)
        elif mode == "pop":
            a *= p
            sc *= 0.6 + 0.4 * p + sin(p * PI) * 0.15
    return {"a": a, "dy": dy, "scale": sc}

## Stable pseudo random number 0..1 for particle i of event id (same picture after any seek).
static func noise(id: int, i: int) -> float:
    var v: float = sin(float(id) * 127.1 + float(i) * 311.7) * 43758.5453
    return v - floorf(v)
