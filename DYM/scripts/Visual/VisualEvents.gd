class_name VisualEvents
extends RefCounted
## Data model of a level's visual events (portable, unit-tested). Stored in level["events"]; levels
## without the key simply have none, so old saves need no migration.
##
## Time is stored in BEATS like the notes (b = start, d = length, d <= 0 means "until the song ends").
## Everything on screen is a pure function of the song time: nothing is accumulated frame by frame,
## so seeking backwards, pausing and replaying always give the same picture. Events never touch notes.

const TYPES := ["bg", "image", "video", "gif", "text", "effect", "color"]
const EFFECTS := ["particles", "glow", "pulse", "flash", "wipe"]
const PRESETS := ["solid", "dusk", "neon", "grid", "aurora", "stripes", "stars"]
const TARGETS := ["bg", "note", "long", "lane", "line", "hit"]
const ANIMS := ["none", "fade", "slide", "pop"]
const MAX_EVENTS := 200
const ANIM_S := 0.35
const MIN_CLIP := 0.25      # beats

static func make(type: String, id: int, beat: float) -> Dictionary:
    # "track" = layer identity (clips of a split share it), "layer" = stacking order of that track,
    # "in" = seconds of the media already consumed before this clip (kept by split / trim)
    var e := {"id": id, "type": type, "b": beat, "d": 8.0, "layer": 0, "track": id, "name": "", "hidden": false, "in": 0.0, "alpha": 1.0, "fade_in": 0.3, "fade_out": 0.3, "x": 0.0, "y": 0.0, "scale": 1.0}
    if type == "bg":
        e["preset"] = "dusk"
        e["asset"] = ""
        e["fit"] = "cover"
        e["color"] = "20243a"
        e["d"] = 0.0
    elif type == "video" or type == "gif":
        e["asset"] = ""
        e["loop"] = true
        e["x"] = 0.5
        e["y"] = 0.35
        e["scale"] = 0.8
        e["rot"] = 0.0
        e["front"] = false
    elif type == "effect":
        e["kind"] = "particles"
        e["color"] = "ffffff"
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
        e["outline"] = true
        e["font"] = "xbold"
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
            if k == "id" or k == "layer" or k == "size" or k == "track":
                e[k] = int(r[k])
            elif k == "asset" or k == "preset" or k == "fit" or k == "kind" or k == "color" or k == "target" or k == "text" or k == "align" or k == "anim_in" or k == "anim_out" or k == "name" or k == "font":
                e[k] = str(r[k])
            elif k == "loop" or k == "front" or k == "hidden" or k == "outline":
                e[k] = bool(r[k])
            else:
                e[k] = float(r[k])
        if str(r["type"]) == "video" and not r.has("front") and str(r.get("fit", "")) != "":
            e["x"] = float(r.get("x", 0.0)) + 0.5
            e["y"] = float(r.get("y", 0.0)) + 0.5
            e["scale"] = float(r.get("scale", 1.0))
            e["cover"] = true
        elif r.has("cover"):
            e["cover"] = bool(r["cover"])
        out.append(e)
        if not r.has("track") or int(r.get("track", 0)) <= 0:
            e["track"] = e["id"]
        if out.size() >= MAX_EVENTS:
            break
    normalize(out)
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
        if t >= s and t < f and not bool(e.get("hidden", false)):
            out.append({"e": e, "a": envelope(e, t, s, f), "age": t - s, "left": f - t, "start": s})
    out.sort_custom(_order)
    return out

## The palette with the active color events blended in (their fades are the smooth transitions).
static func palette(base: Dictionary, act: Array) -> Dictionary:
    var out := base.duplicate()
    var hits: Array = []
    for item in act:
        var e: Dictionary = item["e"]
        if e["type"] != "color":
            continue
        var k: String = str(e["target"])
        if k == "hit":
            hits.append(item)
        elif out.has(k):
            out[k] = _blend(out[k], str(e["color"]), float(item["a"]))
    if not bool(out.get("custom_hit", false)) and out.has("note") and out.has("long"):
        out["fx"] = out["note"]
        out["fx_long"] = out["long"]
    for item in hits:
        var to: String = str(item["e"]["color"])
        for k in ["fx", "fx_long"]:
            if out.has(k):
                out[k] = _blend(out[k], to, float(item["a"]))
    return out

static func _blend(from: Color, hex: String, k: float) -> Color:
    var to := Color(hex)
    return from.lerp(Color(to.r, to.g, to.b, from.a), k)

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

# ---- layers -------------------------------------------------------------------------------------
static func _by_z(a: Dictionary, b: Dictionary) -> bool:
    if int(a["layer"]) != int(b["layer"]):
        return int(a["layer"]) < int(b["layer"])
    if float(a["b"]) != float(b["b"]):
        return float(a["b"]) < float(b["b"])
    return int(a["id"]) < int(b["id"])

static func _by_start(a: Dictionary, b: Dictionary) -> bool:
    return float(a["b"]) < float(b["b"])

## Gives every track its own stacking position 0..n-1 (old saves had many elements on layer 0).
static func normalize(events: Array) -> void:
    var ordered := events.duplicate()
    ordered.sort_custom(_by_z)
    var z := {}
    var n := 0
    for e in ordered:
        var t: int = int(e["track"])
        if not z.has(t):
            z[t] = n
            n += 1
    for e in events:
        e["layer"] = z[int(e["track"])]

## Layers, front-most first: [{track, z, type, name, hidden, clips (by start)}].
static func tracks(events: Array) -> Array:
    var map := {}
    var out: Array = []
    for e in events:
        var t: int = int(e["track"])
        if not map.has(t):
            var row := {"track": t, "z": int(e["layer"]), "type": e["type"], "name": str(e["name"]), "hidden": bool(e["hidden"]), "clips": []}
            map[t] = row
            out.append(row)
        map[t]["clips"].append(e)
    for row in out:
        row["clips"].sort_custom(_by_start)
    out.sort_custom(_top_first)
    return out

static func _top_first(a: Dictionary, b: Dictionary) -> bool:
    return int(a["z"]) > int(b["z"])

## A new element always gets its own new layer on top. Returns it (or {} when the level is full).
static func add(events: Array, type: String, beat: float) -> Dictionary:
    if events.size() >= MAX_EVENTS:
        return {}
    var e := make(type, next_id(events), maxf(beat, 0.0))
    var top := -1
    for o in events:
        top = maxi(top, int(o["layer"]))
    e["layer"] = top + 1
    events.append(e)
    return e

static func by_id(events: Array, id: int) -> Dictionary:
    for e in events:
        if int(e["id"]) == id:
            return e
    return {}

## Cuts clip `id` at `beat` into two clips of the same layer. Media position is preserved and the
## cut is seamless. Returns the id of the second clip, or 0 when the beat is not inside the clip.
static func split(events: Array, id: int, beat: float, spb: float, song_beats: float) -> int:
    var e := by_id(events, id)
    if e.is_empty() or events.size() >= MAX_EVENTS:
        return 0
    var start: float = float(e["b"])
    var open: bool = float(e["d"]) <= 0.0
    var stop: float = song_beats if open else start + float(e["d"])
    if beat < start + MIN_CLIP or beat > stop - MIN_CLIP:
        return 0
    var second := e.duplicate()
    second["id"] = next_id(events)
    second["b"] = beat
    second["d"] = 0.0 if open else stop - beat
    second["in"] = float(e["in"]) + (beat - start) * spb
    second["fade_in"] = 0.0
    e["d"] = beat - start
    e["fade_out"] = 0.0
    events.append(second)
    return int(second["id"])

## Moves the start of a clip keeping its end; media stays aligned.
static func trim_left(e: Dictionary, new_b: float, spb: float, song_beats: float) -> void:
    var start: float = float(e["b"])
    var open: bool = float(e["d"]) <= 0.0
    var stop: float = song_beats if open else start + float(e["d"])
    var b: float = clampf(new_b, maxf(start - float(e["in"]) / spb, 0.0) if e["type"] == "video" or e["type"] == "gif" else 0.0, stop - MIN_CLIP)
    e["in"] = maxf(float(e["in"]) + (b - start) * spb, 0.0)
    e["b"] = b
    if not open:
        e["d"] = stop - b

## dir +1 = towards the front, -1 = towards the back.
static func move_layer(events: Array, track: int, dir: int) -> bool:
    normalize(events)
    var z := -1
    for e in events:
        if int(e["track"]) == track:
            z = int(e["layer"])
    var other := z + dir
    var swapped := false
    for e in events:
        if int(e["layer"]) == other and int(e["track"]) != track:
            swapped = true
    if z < 0 or not swapped:
        return false
    for e in events:
        if int(e["track"]) == track:
            e["layer"] = other
        elif int(e["layer"]) == other:
            e["layer"] = z
    return true

static func set_track(events: Array, track: int, key: String, value: Variant) -> void:
    for e in events:
        if int(e["track"]) == track:
            e[key] = value

static func remove_clip(events: Array, id: int) -> void:
    for i in range(events.size() - 1, -1, -1):
        if int(events[i]["id"]) == id:
            events.remove_at(i)
    normalize(events)

## Copy of a clip on a new layer of its own. Returns its id (0 when full).
static func duplicate_clip(events: Array, id: int) -> int:
    var e := by_id(events, id)
    if e.is_empty() or events.size() >= MAX_EVENTS:
        return 0
    var c := e.duplicate()
    c["id"] = next_id(events)
    c["track"] = c["id"]
    var top := -1
    for o in events:
        top = maxi(top, int(o["layer"]))
    c["layer"] = top + 1
    events.append(c)
    return int(c["id"])
