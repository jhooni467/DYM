class_name LayerTimeline
extends Control
## One row per layer (front layer on top), with its clips on a beat ruler and a fixed playhead.
## Drag horizontally on empty space / the ruler to move through the song, vertically to scroll the
## layers. Tap a clip to select it (tap again: edit), drag it to move it, drag the ends of the
## selected clip to trim. The eye hides a layer.

signal picked(id: int)
signal open_requested(id: int)
signal hide_toggled(track: int)
signal scrub(beat: float)
signal edit_begin
signal edited

const ROW := 42.0
const RULER := 24.0
const LABEL := 104.0
const HANDLE := 22.0
const COLORS := {"bg": "4f7df0", "image": "2bb7c9", "video": "c95cf0", "gif": "ff7ab6", "text": "35b37e", "effect": "f2a63c", "color": "ee5a5a"}

var events: Array = []
var sel := 0
var now := 0.0
var song_beats := 64.0
var span := 16.0
var spb := 0.5
var scroll := 0.0
var _mode := ""
var _from := Vector2.ZERO
var _clip: Dictionary = {}
var _b0 := 0.0
var _d0 := 0.0
var _now0 := 0.0
var _scroll0 := 0.0
var _began := false
var _was_selected := false
var _track_hit := 0

func _init() -> void:
    custom_minimum_size = Vector2(0, RULER + ROW * 4.0)
    clip_contents = true

func _px() -> float:
    return maxf(size.x - LABEL, 1.0) / span

func _x(beat: float) -> float:
    return LABEL + (beat - (now - span * 0.3)) * _px()

func _end(e: Dictionary) -> float:
    return float(e["b"]) + float(e["d"]) if float(e["d"]) > 0.0 else maxf(song_beats, float(e["b"]) + 1.0)

func _bar(e: Dictionary, row: int) -> Rect2:
    var x0 := _x(float(e["b"]))
    return Rect2(x0 + 1.0, RULER + row * ROW - scroll + 4.0, maxf(_x(_end(e)) - x0 - 2.0, 10.0), ROW - 8.0)

func _max_scroll() -> float:
    return maxf(VisualEvents.tracks(events).size() * ROW - (size.y - RULER), 0.0)

## Scrolls so the layer holding clip `id` is visible.
func reveal(id: int) -> void:
    var rows := VisualEvents.tracks(events)
    for i in rows.size():
        for e in rows[i]["clips"]:
            if int(e["id"]) == id:
                scroll = clampf(scroll, (i + 1) * ROW - (size.y - RULER), i * ROW)
                scroll = clampf(scroll, 0.0, _max_scroll())
    queue_redraw()

func _gui_input(ev: InputEvent) -> void:
    if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
        if ev.pressed:
            _press(ev.position)
        else:
            _release(ev.position)
        accept_event()
    elif ev is InputEventMouseMotion and _mode != "":
        _motion(ev.position)
        accept_event()

func _press(p: Vector2) -> void:
    _from = p
    _now0 = now
    _scroll0 = scroll
    _began = false
    _clip = {}
    _track_hit = 0
    _mode = "pan"
    var rows := VisualEvents.tracks(events)
    var row := int(floorf((p.y - RULER + scroll) / ROW))
    if p.y < RULER or row < 0 or row >= rows.size():
        return
    _track_hit = int(rows[row]["track"])
    if p.x < LABEL:
        _mode = "label"
        return
    var clips: Array = rows[row]["clips"]
    for e in clips:
        var r := _bar(e, row)
        var grow := HANDLE * 0.5 if int(e["id"]) == sel else 0.0
        if p.x >= r.position.x - grow and p.x <= r.end.x + grow:
            _clip = e
    if _clip.is_empty():
        return
    _was_selected = int(_clip["id"]) == sel
    _b0 = float(_clip["b"])
    _d0 = float(_clip["d"])
    _mode = "move"
    if _was_selected:
        var bar := _bar(_clip, row)
        if p.x > bar.end.x - HANDLE:
            _mode = "trim_r"
        elif p.x < bar.position.x + HANDLE and bar.size.x > HANDLE * 2.0:
            _mode = "trim_l"

func _motion(p: Vector2) -> void:
    var d := p - _from
    if not _began:
        if d.length() < 9.0:
            return
        _began = true
        if absf(d.y) > absf(d.x):
            _mode = "scroll"          # a vertical swipe scrolls the layers, even if it starts on a clip
        elif _mode == "label":
            _mode = "pan"
        if _mode == "move" or _mode == "trim_l" or _mode == "trim_r":
            sel = int(_clip["id"])
            picked.emit(sel)
            edit_begin.emit()
    var db: float = snappedf(d.x / _px(), 0.25)
    if _mode == "scroll":
        scroll = clampf(_scroll0 - d.y, 0.0, _max_scroll())
    elif _mode == "pan":
        scrub.emit(maxf(_now0 - d.x / _px(), 0.0))
    elif _mode == "move":
        _clip["b"] = maxf(_b0 + db, 0.0)
    elif _mode == "trim_r":
        var base: float = _d0 if _d0 > 0.0 else maxf(song_beats - _b0, 1.0)
        _clip["d"] = maxf(base + db, VisualEvents.MIN_CLIP)
    elif _mode == "trim_l":
        VisualEvents.trim_left(_clip, _b0 + db, spb, song_beats)
    queue_redraw()

func _release(p: Vector2) -> void:
    var mode := _mode
    _mode = ""
    if _began:
        if mode == "move" or mode == "trim_l" or mode == "trim_r":
            edited.emit()
        return
    if mode == "label":
        if p.x < 34.0:
            hide_toggled.emit(_track_hit)
        else:
            for e in events:       # select the clip of that layer under (or nearest before) the playhead
                if int(e["track"]) == _track_hit:
                    _clip = e
                    if now >= float(e["b"]) and now < _end(e):
                        break
            sel = int(_clip.get("id", 0))
            picked.emit(sel)
    elif mode == "pan":
        if p.y < RULER:
            scrub.emit(maxf(now - span * 0.3 + (p.x - LABEL) / _px(), 0.0))
    elif not _clip.is_empty():
        if _was_selected:
            open_requested.emit(int(_clip["id"]))
        else:
            sel = int(_clip["id"])
            picked.emit(sel)
    queue_redraw()

static func layer_name(row: Dictionary) -> String:
    if str(row["name"]) != "":
        return row["name"]
    var first: Dictionary = row["clips"][0]
    if row["type"] == "text" and str(first["text"]) != "":
        return str(first["text"]).replace("\n", " ")
    return I18n.t("ev." + str(row["type"])) + " " + str(row["track"])

func _draw() -> void:
    var fg := DUI.fg()
    var f := DUI.font("bold")
    var rows := VisualEvents.tracks(events)
    for i in rows.size():
        var row: Dictionary = rows[i]
        var y := RULER + i * ROW - scroll
        if y + ROW < RULER or y > size.y:
            continue
        if i % 2 == 0:
            draw_rect(Rect2(0, y, size.x, ROW), Color(fg.r, fg.g, fg.b, 0.07))
        for e in row["clips"]:
            var r := _bar(e, i)
            if r.end.x < LABEL or r.position.x > size.x:
                continue
            var col := Color(str(COLORS[row["type"]]))
            col.a = 0.35 if row["hidden"] else 1.0
            draw_style_box(DUI.sb(col, 9, 0.0), r)
            if int(e["id"]) == sel:
                var ring := DUI.sb(Color(0, 0, 0, 0), 10, 0.0)
                ring.set_border_width_all(3)
                ring.border_color = fg
                draw_style_box(ring, r.grow(2.0))
                draw_rect(Rect2(r.position.x + 4.0, r.position.y + 7.0, 4.0, r.size.y - 14.0), Color.WHITE)
                draw_rect(Rect2(r.end.x - 8.0, r.position.y + 7.0, 4.0, r.size.y - 14.0), Color.WHITE)
    draw_rect(Rect2(0, RULER, LABEL, size.y - RULER), DUI.card())
    for i in rows.size():
        var row2: Dictionary = rows[i]
        var y2 := RULER + i * ROW - scroll
        if y2 + ROW < RULER or y2 > size.y:
            continue
        var c := Vector2(17, y2 + ROW * 0.5)
        var ink := Color(fg.r, fg.g, fg.b, 0.4 if row2["hidden"] else 1.0)
        draw_arc(c + Vector2(0, 6), 11.0, PI * 1.22, PI * 1.78, 10, ink, 3.0, true)
        draw_arc(c - Vector2(0, 6), 11.0, PI * 0.22, PI * 0.78, 10, ink, 3.0, true)
        draw_circle(c, 3.5, ink)
        if row2["hidden"]:
            draw_line(c + Vector2(-9, 8), c + Vector2(9, -8), ink, 3.0, true)
        draw_rect(Rect2(32, y2 + 9, 4, ROW - 18), Color(str(COLORS[row2["type"]])))
        draw_string(f, Vector2(41, y2 + ROW * 0.5 + 5.0), layer_name(row2), HORIZONTAL_ALIGNMENT_LEFT, LABEL - 45.0, 14, ink)
    draw_rect(Rect2(0, 0, size.x, RULER), DUI.card())
    var b := ceilf(now - span * 0.3)
    var step := 4.0 if span <= 32.0 else 8.0
    while b <= now + span:
        if b >= 0.0 and _x(b) >= LABEL:
            var major := fmod(b, step) < 0.001
            draw_line(Vector2(_x(b), RULER - (10.0 if major else 5.0)), Vector2(_x(b), RULER), Color(fg.r, fg.g, fg.b, 0.6), 2.0)
            if major:
                draw_string(f, Vector2(_x(b) + 3.0, 14.0), str(int(b)), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, fg)
        b += 1.0
    if rows.is_empty():
        draw_string(f, Vector2(0, RULER + 40.0), I18n.t("visual.empty"), HORIZONTAL_ALIGNMENT_CENTER, size.x, 15, Color(fg.r, fg.g, fg.b, 0.7))
    var px := _x(now)
    draw_rect(Rect2(px - 1.5, 0, 3.0, size.y), DUI.LIME_D)
    draw_circle(Vector2(px, 8), 7.0, DUI.LIME_D)
