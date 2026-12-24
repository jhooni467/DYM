class_name EventTrack
extends Control
## Mini timeline of the visual events: one row per category, the playhead at one quarter.
## Tap a bar to select it, drag it to move it, drag its right end to change its length; drag empty
## space to move through the song. It edits events only - never notes.

signal picked(id: int)
signal edit_begin
signal edited
signal scrub(beat: float)

const ROW := 26.0
const LABEL_W := 74.0
const SPAN := 16.0      # beats visible
const COLORS := {"bg": "4f7df0", "video": "c95cf0", "effect": "f2a63c", "color": "ee5a5a", "text": "35b37e", "image": "2bb7c9"}

var events: Array = []
var sel := 0
var now := 0.0
var _mode := ""
var _from := Vector2.ZERO
var _b0 := 0.0
var _d0 := 0.0
var _now0 := 0.0
var _began := false

func _init() -> void:
    custom_minimum_size = Vector2(0, ROW * 6.0)
    clip_contents = true

func _px_per_beat() -> float:
    return maxf(size.x - LABEL_W, 1.0) / SPAN

func _x(beat: float) -> float:
    return LABEL_W + (beat - (now - SPAN * 0.25)) * _px_per_beat()

func _bar(e: Dictionary) -> Rect2:
    var row := VisualEvents.TYPES.find(e["type"])
    var x0 := _x(float(e["b"]))
    var d: float = float(e["d"])
    var x1 := _x(float(e["b"]) + d) if d > 0.0 else size.x + 40.0
    return Rect2(x0, row * ROW + 3.0, maxf(x1 - x0, 14.0), ROW - 6.0)

func _hit(pos: Vector2) -> Dictionary:
    var best := {}
    for e in events:
        if _bar(e).grow(3.0).has_point(pos):
            if int(e["id"]) == sel:
                return e
            best = e
    return best

func _gui_input(ev: InputEvent) -> void:
    if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
        if ev.pressed:
            var e := _hit(ev.position)
            _from = ev.position
            _now0 = now
            _began = false
            if e.is_empty():
                _mode = "scrub"
                return
            var was: bool = int(e["id"]) == sel
            sel = int(e["id"])
            picked.emit(sel)
            _b0 = float(e["b"])
            _d0 = float(e["d"])
            var r := _bar(e)
            _mode = "resize" if (was and _d0 > 0.0 and ev.position.x > r.end.x - 24.0) else "move"
        else:
            if _began:
                edited.emit()
            _mode = ""
        queue_redraw()
    elif ev is InputEventMouseMotion and _mode != "":
        var dx: float = ev.position.x - _from.x
        if _mode == "scrub":
            scrub.emit(maxf(_now0 - dx / _px_per_beat(), 0.0))
            return
        if absf(dx) < 8.0 and not _began:
            return
        for e in events:
            if int(e["id"]) == sel:
                if not _began:
                    _began = true
                    edit_begin.emit()
                var db: float = snappedf(dx / _px_per_beat(), 0.25)
                if _mode == "move":
                    e["b"] = maxf(_b0 + db, 0.0)
                else:
                    e["d"] = maxf(_d0 + db, 0.25)
        queue_redraw()

func _draw() -> void:
    var fg := DUI.fg()
    var f := DUI.font("bold")
    for i in VisualEvents.TYPES.size():
        if i % 2 == 0:
            draw_rect(Rect2(0, i * ROW, size.x, ROW), Color(fg.r, fg.g, fg.b, 0.07))
    var b := ceilf(now - SPAN * 0.25)
    while b <= now + SPAN * 0.75:
        if b >= 0.0:
            var bar := int(b) % 4 == 0
            draw_line(Vector2(_x(b), 0), Vector2(_x(b), size.y), Color(fg.r, fg.g, fg.b, 0.25 if bar else 0.09), 2.0 if bar else 1.0)
        b += 1.0
    for e in events:
        var r := _bar(e)
        if r.end.x < LABEL_W or r.position.x > size.x:
            continue
        var col := Color(str(COLORS[e["type"]]))
        var live: bool = now >= float(e["b"]) and (float(e["d"]) <= 0.0 or now < float(e["b"]) + float(e["d"]))
        col.a = 1.0 if live else 0.6
        draw_style_box(DUI.sb(col, 8, 0.0), r)
        if int(e["id"]) == sel:
            var ring := DUI.sb(Color(0, 0, 0, 0), 10, 0.0)
            ring.set_border_width_all(3)
            ring.border_color = fg
            draw_style_box(ring, r.grow(2.0))
            if float(e["d"]) > 0.0:
                draw_rect(Rect2(r.end.x - 7.0, r.position.y + 4.0, 4.0, r.size.y - 8.0), Color.WHITE)
    draw_rect(Rect2(0, 0, LABEL_W, size.y), DUI.card())
    for i in VisualEvents.TYPES.size():
        draw_circle(Vector2(8, i * ROW + ROW * 0.5), 5.0, Color(str(COLORS[VisualEvents.TYPES[i]])))
        draw_string(f, Vector2(17, i * ROW + ROW * 0.5 + 5.0), I18n.t("ev." + VisualEvents.TYPES[i]), HORIZONTAL_ALIGNMENT_LEFT, LABEL_W - 19.0, 14, fg)
    draw_rect(Rect2(_x(now) - 2.0, 0, 4.0, size.y), DUI.LIME_D)
