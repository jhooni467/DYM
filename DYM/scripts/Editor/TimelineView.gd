class_name TimelineView
extends Control
## Vertical 4-lane timeline. The play line is at 78% of the height; the future is above it.
## Tools: pan, note (tap = add/remove), long (drag), select (tap, drag to move, drag top edge to resize).
##
## Input model (robust on Android): one pointer owns a gesture; touch-cancel aborts it and puts
## everything back as it was (an interrupted drag never commits a half edit); a second finger is
## ignored; a real mouse is distinguished from the mouse Godot synthesises from touch; a quick
## double tap on the same cell is treated as ONE action (the second tap used to undo the first).

signal edited
signal state_changed

const EMULATED := -1
const MOUSE_PTR := 1000
const NO_PTR := -999
const DOUBLE_TAP_MS := 300
const PAN_SLOP := 12.0

var level: Dictionary = {}
var cur_tool := "note"
var snap := 4
var zoom := 120.0
var sel: Array = []
var undo_stack: Array = []
var redo_stack: Array = []
var metronome := false
var _d: Dictionary = {}
var _ptr := NO_PTR
var _resume_after_pan := false
var _last_tap := {"cell": "", "ms": -100000}
var _last_t := 0.0
var _drawn := ""
var _box := StyleBoxFlat.new()
var _ring := StyleBoxFlat.new()

func _ready() -> void:
    clip_contents = true
    _ring.bg_color = Color(0, 0, 0, 0)
    _ring.set_border_width_all(3)
    _ring.border_color = DUI.LIME_D
    _ring.set_corner_radius_all(10)

func spb() -> float:
    return 60.0 / float(level["bpm"])
func off() -> float:
    return float(level["offset"]) / 1000.0
func beat_of(t: float) -> float:
    return (t - off()) / spb()
func hit_y() -> float:
    return size.y * 0.78
func beat_at_y(y: float) -> float:
    return beat_of(Music.time()) + (hit_y() - y) / zoom
func snap_b(b: float) -> float:
    return maxf(0.0, roundf(b * snap) / float(snap))
func _lane(x: float) -> int:
    return clampi(int(x / (size.x / 4.0)), 0, 3)
func note_h(n) -> float:
    return float(n["l"]) * zoom if float(n["l"]) > 0.0 else maxf(18.0, zoom * 0.4)
func note_bottom(n, cb: float) -> float:
    return hit_y() - (float(n["t"]) - cb) * zoom

func note_at(pos: Vector2) -> Variant:
    var cb := beat_of(Music.time())
    var arr: Array = level["notes"]
    for i in range(arr.size() - 1, -1, -1):
        var n = arr[i]
        if int(n["k"]) != _lane(pos.x):
            continue
        var b := note_bottom(n, cb)
        if pos.y <= b + 8.0 and pos.y >= b - note_h(n) - 8.0:
            return n
    return null

# ---- edit operations -------------------------------------------------------
func _notify() -> void:
    state_changed.emit()
    queue_redraw()

func _push() -> void:
    undo_stack.append(level["notes"].duplicate(true))
    if undo_stack.size() > 100:
        undo_stack.pop_front()
    redo_stack.clear()

## Sorts and removes exact duplicates (same lane + time) so a note can always be addressed by value.
func commit() -> void:
    level["notes"].sort_custom(func(a, b): return float(a["t"]) < float(b["t"]))
    var seen := {}
    var clean: Array = []
    for n in level["notes"]:
        var key := "%d:%d" % [int(n["k"]), int(roundf(float(n["t"]) * 1000.0))]
        if seen.has(key):
            sel.erase(n)
            continue
        seen[key] = true
        clean.append(n)
    level["notes"] = clean
    edited.emit()
    _notify()

func undo() -> void:
    if undo_stack.is_empty():
        return
    redo_stack.append(level["notes"].duplicate(true))
    level["notes"] = undo_stack.pop_back()
    sel.clear()
    commit()

func redo() -> void:
    if redo_stack.is_empty():
        return
    undo_stack.append(level["notes"].duplicate(true))
    level["notes"] = redo_stack.pop_back()
    sel.clear()
    commit()

func delete_selected() -> void:
    if sel.is_empty():
        return
    _push()
    for n in sel:
        level["notes"].erase(n)
    sel.clear()
    commit()

func select_all() -> void:
    sel = level["notes"].duplicate()
    _notify()

func duplicate_selected() -> void:
    if sel.is_empty():
        return
    var mn := 1.0e9
    var mx := 0.0
    for n in sel:
        mn = minf(mn, float(n["t"]))
        mx = maxf(mx, float(n["t"]) + float(n["l"]))
    var shift := maxf(ceilf((mx - mn) * snap) / float(snap), 1.0 / float(snap))
    _push()
    var fresh: Array = []
    for n in sel:
        var c := {"t": float(n["t"]) + shift, "k": int(n["k"]), "l": float(n["l"])}
        level["notes"].append(c)
        fresh.append(c)
    sel = fresh
    commit()

func _toggle_note(lane: int, b: float, hit) -> void:
    if hit != null:
        _push()
        level["notes"].erase(hit)
        sel.erase(hit)
    else:
        for n in level["notes"]:
            if int(n["k"]) == lane and absf(float(n["t"]) - b) < 0.001:
                return
        _push()
        level["notes"].append({"t": b, "k": lane, "l": 0.0})
        Music.blip(520.0 + 90.0 * lane)
    commit()

# ---- input -----------------------------------------------------------------
func _gui_input(ev: InputEvent) -> void:
    if ev is InputEventScreenTouch:
        if ev.pressed:
            _press(ev.index, ev.position)
        elif ev.index == _ptr:
            _release(ev.position, bool(ev.canceled))
    elif ev is InputEventScreenDrag:
        if ev.index == _ptr:
            _move(ev.position)
    elif ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT and ev.device != EMULATED:
        if ev.pressed:
            _press(MOUSE_PTR, ev.position)
        elif _ptr == MOUSE_PTR:
            _release(ev.position, false)
    elif ev is InputEventMouseMotion and _ptr == MOUSE_PTR and ev.device != EMULATED:
        _move(ev.position)

func _press(idx: int, pos: Vector2) -> void:
    if _ptr != NO_PTR:
        if idx != _ptr:
            return            # second finger: ignored while a gesture is active
        _abort()              # same pointer pressed again: its release was lost, drop the stale gesture
    _ptr = idx
    _down(pos)

func _release(pos: Vector2, cancelled: bool) -> void:
    _ptr = NO_PTR
    if cancelled:
        _abort()
    else:
        _up(pos)

## Interrupted gesture (touch-cancel, lost release, tool switched): restore, never commit.
func _abort() -> void:
    _ptr = NO_PTR
    if _d.is_empty():
        return
    var d := _d
    _d = {}
    var m: String = d["mode"]
    if m == "move" and d.has("orig"):
        for o in d["orig"]:
            o["n"]["t"] = o["t"]
            o["n"]["k"] = o["k"]
    elif m == "resize" and d.has("l0"):
        d["hit"]["l"] = d["l0"]
    if d.get("pushed", false) and not undo_stack.is_empty():
        undo_stack.pop_back()
    if _resume_after_pan:
        _resume_after_pan = false
        Music.resume()
    queue_redraw()

func _down(pos: Vector2) -> void:
    var hit: Variant = note_at(pos)
    _d = {"p0": pos, "t0": Music.time(), "moved": cur_tool == "pan", "engaged": false, "mode": "tap", "hit": hit, "pushed": false}
    var braw := beat_at_y(pos.y)
    _d["braw"] = braw
    match cur_tool:
        "long":
            _d["mode"] = "long"
            _d["b0"] = snap_b(braw)
            _d["b1"] = _d["b0"]
            _d["k"] = _lane(pos.x)
        "select":
            if hit != null and sel.has(hit):
                var cb := beat_of(Music.time())
                var edge: bool = float(hit["l"]) > 0.0 and pos.y < note_bottom(hit, cb) - note_h(hit) + 28.0
                _d["mode"] = "resize" if (edge and sel.size() == 1) else "move"
                _d["k0"] = _lane(pos.x)
                _d["l0"] = float(hit["l"])
                _d["orig"] = sel.map(func(n): return {"n": n, "t": float(n["t"]), "k": int(n["k"])})
            elif hit != null:
                _d["mode"] = "tapsel"
            else:
                _d["mode"] = "pan"
        "pan":
            _d["mode"] = "pan"

## Panning scrubs the song position. Playback is paused while the finger drags (and resumed on
## release): seeking a PLAYING song every touch event restarted the audio each time and the drag
## was based on a stale start time, so the timeline snapped back.
func _engage_pan(pos: Vector2) -> void:
    if Music.playing:
        _resume_after_pan = true
        Music.pause()
    _d["t0"] = Music.time()
    _d["p0"] = pos
    _d["engaged"] = true

func _move(pos: Vector2) -> void:
    if _d.is_empty():
        return
    var m: String = _d["mode"]
    if m == "tap" or m == "pan":
        if not _d["moved"]:
            if pos.distance_to(_d["p0"]) <= PAN_SLOP:
                return
            _d["moved"] = true
            _d["mode"] = "pan"
        if not _d["engaged"]:
            _engage_pan(pos)
        Music.seek(float(_d["t0"]) - (pos.y - float(_d["p0"].y)) / zoom * spb())
    elif m == "long":
        _d["b1"] = snap_b(beat_at_y(pos.y))
        queue_redraw()
    elif m == "move":
        if not _d["pushed"]:
            _push()
            _d["pushed"] = true
        var db := roundf((beat_at_y(pos.y) - float(_d["braw"])) * snap) / float(snap)
        var dk := _lane(pos.x) - int(_d["k0"])
        for o in _d["orig"]:
            o["n"]["t"] = maxf(0.0, float(o["t"]) + db)
            o["n"]["k"] = clampi(int(o["k"]) + dk, 0, 3)
        queue_redraw()
    elif m == "resize":
        if not _d["pushed"]:
            _push()
            _d["pushed"] = true
        var n = _d["hit"]
        n["l"] = maxf(1.0 / float(snap), snap_b(beat_at_y(pos.y)) - float(n["t"]))
        queue_redraw()

func _up(pos: Vector2) -> void:
    if _d.is_empty():
        return
    var d := _d
    _d = {}
    if _resume_after_pan:
        _resume_after_pan = false
        Music.resume()
    match d["mode"]:
        "tap":
            if not d["moved"]:
                var lane := _lane(pos.x)
                var b := snap_b(beat_at_y(pos.y))
                var cell := "%d:%d" % [lane, int(roundf(b * 1000.0))]
                var now := Time.get_ticks_msec()
                var dbl: bool = cell == str(_last_tap["cell"]) and now - int(_last_tap["ms"]) <= DOUBLE_TAP_MS
                _last_tap = {"cell": cell, "ms": now}
                if not dbl:
                    _toggle_note(lane, b, d["hit"])
        "tapsel":
            if sel.has(d["hit"]):
                sel.erase(d["hit"])
            else:
                sel.append(d["hit"])
            _notify()
        "pan":
            if not d["moved"] and cur_tool == "select":
                sel.clear()
                _notify()
        "long":
            var ln: float = float(d["b1"]) - float(d["b0"])
            if ln >= 1.0 / float(snap) - 0.0001:
                _push()
                level["notes"].append({"t": d["b0"], "k": d["k"], "l": ln})
                commit()
        "move", "resize":
            commit()
    queue_redraw()

func set_tool(t: String) -> void:
    _abort()
    cur_tool = t
    _notify()

# ---- playback clicks + drawing -------------------------------------------
func _process(_dt: float) -> void:
    if level.is_empty():
        return
    var t := Music.time()
    if Music.playing:
        var b1 := beat_of(_last_t)
        var b2 := beat_of(t)
        if b2 > b1 and b2 - b1 < 2.0:
            if metronome:
                for k in range(int(floor(b1)) + 1, int(floor(b2)) + 1):
                    Music.blip(1000.0 if k % 4 == 0 else 700.0)
            for n in level["notes"]:
                if float(n["t"]) > b1 and float(n["t"]) <= b2:
                    Music.blip(520.0 + 90.0 * int(n["k"]))
    _last_t = t
    # redraw only when something visible changed (edits call queue_redraw themselves)
    var key := "%.4f|%.2f|%s|%d|%d" % [t, zoom, size, snap, int(Music.playing)]
    if key != _drawn or not _d.is_empty():
        _drawn = key
        queue_redraw()

func _rr(r: Rect2, c: Color) -> void:
    _box.bg_color = c
    _box.set_corner_radius_all(10)
    draw_style_box(_box, r)

func _palette(dark: bool) -> Dictionary:
    if dark:
        return {"bg": Color("11160f"), "lane": Color("2a3326"), "note": Color("b4d84a"), "long": Color("7fb02a"), "line": DUI.LIME_D, "fx": DUI.LIME}
    return {"bg": Color("f6fdea"), "lane": Color("cfe597"), "note": Color("151815"), "long": Color("2b3a12"), "line": DUI.LIME_D, "fx": DUI.LIME}

func _draw() -> void:
    if level.is_empty():
        return
    var w := size.x
    var h := size.y
    var lw := w / 4.0
    var hy := hit_y()
    var cb := beat_of(Music.time())
    var dark := DUI.dark()
    var pal := _palette(dark)
    var ts := NoteArt.tap_style(Settings.tap_style)
    var ls := NoteArt.long_style(Settings.long_style)
    draw_rect(Rect2(0, 0, w, h), pal["bg"])
    for i in 4:
        if i % 2 == 0:
            draw_rect(Rect2(i * lw, 0, lw, h), Color(1, 1, 1, 0.04) if dark else Color(0.4, 0.5, 0.1, 0.07))
    var lc := Color(1, 1, 1) if dark else Color(0.23, 0.31, 0.08)
    var step := 1.0 / float(snap)
    if step * zoom < 7.0:
        step = 1.0
    var top_b := cb + hy / zoom
    var bot_b := cb - (h - hy) / zoom
    var f := DUI.font("bold")
    var b := ceilf(bot_b / step) * step
    while b <= top_b:
        var y := hy - (b - cb) * zoom
        var on_beat := absf(b - roundf(b)) < 0.0001
        var bar := on_beat and int(roundf(b)) % 4 == 0
        var a := 0.55 if bar else (0.25 if on_beat else 0.1)
        draw_line(Vector2(0, y), Vector2(w, y), Color(lc.r, lc.g, lc.b, a), 2.0 if bar else 1.0)
        if bar and b >= 0.0:
            draw_string(f, Vector2(6, y - 4), str(int(roundf(b)) / 4 + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(lc.r, lc.g, lc.b, 0.8))
        b += step
    for n in level["notes"]:
        var by := note_bottom(n, cb)
        var nh := note_h(n)
        if by - nh > h or by < 0.0:
            continue
        var r := Rect2(int(n["k"]) * lw + 4, by - nh, lw - 8, nh - 2)
        if float(n["l"]) > 0.0:
            NoteArt.draw_long(self, r, maxf(18.0, zoom * 0.4), ls, pal, NoteArt.NORMAL, 0.0, zoom, ts)
        else:
            NoteArt.draw_tap(self, r, ts, pal, NoteArt.NORMAL)
        if sel.has(n):
            draw_style_box(_ring, r.grow(2))
    if not _d.is_empty() and _d["mode"] == "long":
        var y0: float = hy - (float(_d["b0"]) - cb) * zoom
        var y1: float = hy - (float(_d["b1"]) - cb) * zoom
        if absf(y0 - y1) > 4.0:
            var pr := Rect2(int(_d["k"]) * lw + 4, minf(y0, y1), lw - 8, absf(y0 - y1))
            NoteArt.draw_long(self, pr, maxf(18.0, zoom * 0.4), ls, pal, NoteArt.INACTIVE, 0.0, zoom, ts)
    draw_rect(Rect2(0, hy - 2, w, 4), DUI.LIME_D)
