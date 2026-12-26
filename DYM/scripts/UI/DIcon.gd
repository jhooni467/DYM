class_name DIcon
extends Control
## Vector icons drawn in code (no font glyph or texture dependencies).
## Written in the portable GDScript subset so tools/tests/render_sheets.py can rasterise the real
## drawing code for review. Each icon is drawn on a 24x24 grid centred in the control.

var kind := "plus"
var col := Color.WHITE
var filled := false

func _p(c: Vector2, u: float, x: float, y: float) -> Vector2:
    return c + Vector2(x, y) * u

## Thick strokes with round ends and joints (Godot's lines are square-cut).
func _seg(a: Vector2, b: Vector2, w: float) -> void:
    draw_line(a, b, col, w, true)
    draw_circle(a, w * 0.5, col)
    draw_circle(b, w * 0.5, col)

func _path(pts: PackedVector2Array, w: float) -> void:
    draw_polyline(pts, col, w, true)
    for q in pts:
        draw_circle(q, w * 0.5, col)

func _line(c: Vector2, u: float, w: float, x0: float, y0: float, x1: float, y1: float) -> void:
    _seg(_p(c, u, x0, y0), _p(c, u, x1, y1), w)

func _poly(c: Vector2, u: float, pts: Array) -> void:
    var arr := PackedVector2Array()
    for q in pts:
        arr.append(_p(c, u, float(q[0]), float(q[1])))
    draw_colored_polygon(arr, col)

func _frame(c: Vector2, u: float, w: float, x0: float, y0: float, x1: float, y1: float) -> void:
    var arr := PackedVector2Array()
    arr.append(_p(c, u, x0, y0))
    arr.append(_p(c, u, x1, y0))
    arr.append(_p(c, u, x1, y1))
    arr.append(_p(c, u, x0, y1))
    arr.append(_p(c, u, x0, y0))
    _path(arr, w)

func _curve(c: Vector2, u: float, w: float, cx: float, cy: float, r: float, a0: float, a1: float) -> void:
    var arr := PackedVector2Array()
    for i in range(19):
        var a: float = a0 + (a1 - a0) * float(i) / 18.0
        arr.append(_p(c, u, cx + cos(a) * r, cy + sin(a) * r))
    _path(arr, w)

func _draw() -> void:
    var u := minf(size.x, size.y) / 24.0
    var c := size / 2.0
    var w := maxf(3.0, 2.9 * u)
    if kind == "plus":
        _line(c, u, w, -7, 0, 7, 0)
        _line(c, u, w, 0, -7, 0, 7)
    elif kind == "minus":
        _line(c, u, w, -7, 0, 7, 0)
    elif kind == "list":
        for i in range(3):
            _line(c, u, w, -8, -6 + i * 6, 8 - (4 if i == 2 else 0), -6 + i * 6)
    elif kind == "globe":
        draw_arc(c, 9 * u, 0, TAU, 32, col, w, true)
        _line(c, u, w * 0.8, -9, 0, 9, 0)
        var pts := PackedVector2Array()
        for i in range(25):
            var a := TAU * i / 24.0
            pts.append(c + Vector2(cos(a) * 4.5, sin(a) * 9.0) * u)
        _path(pts, w * 0.8)
    elif kind == "gear":
        draw_arc(c, 6 * u, 0, TAU, 24, col, w, true)
        for i in range(8):
            var a2 := TAU * i / 8.0
            _seg(c + Vector2(cos(a2), sin(a2)) * 8 * u, c + Vector2(cos(a2), sin(a2)) * 11 * u, w)
        draw_circle(c, 2.2 * u, col)
    elif kind == "heart":
        var hp := PackedVector2Array()
        for i in range(41):
            var t := TAU * i / 40.0
            var x := 16.0 * pow(sin(t), 3.0)
            var y := -(13.0 * cos(t) - 5.0 * cos(2.0 * t) - 2.0 * cos(3.0 * t) - cos(4.0 * t))
            hp.append(c + Vector2(x, y + 1.0) * 0.55 * u)
        if filled:
            draw_colored_polygon(hp, col)
        else:
            _path(hp, w)
    elif kind == "pencil":
        _line(c, u, w * 1.8, -6, 6, 6, -6)
        _poly(c, u, [[-9, 9], [-7, 4], [-4, 7]])
    elif kind == "dots":
        for i in range(3):
            draw_circle(c + Vector2(-6 + i * 6, 0) * u, 2.0 * u, col)
    elif kind == "play":
        _poly(c, u, [[-5, -8], [-5, 8], [8, 0]])
    elif kind == "pause":
        draw_rect(Rect2(c + Vector2(-6, -7) * u, Vector2(4, 14) * u), col)
        draw_rect(Rect2(c + Vector2(2, -7) * u, Vector2(4, 14) * u), col)
    elif kind == "back":
        _line(c, u, w, 7, 0, -7, 0)
        _line(c, u, w, -7, 0, -1, -6)
        _line(c, u, w, -7, 0, -1, 6)
    elif kind == "x":
        _line(c, u, w, -6, -6, 6, 6)
        _line(c, u, w, -6, 6, 6, -6)
    elif kind == "pan":
        # drag the timeline up / down: double-headed vertical arrow
        _line(c, u, w, 0, -8, 0, 8)
        _line(c, u, w, 0, -8, -5, -3)
        _line(c, u, w, 0, -8, 5, -3)
        _line(c, u, w, 0, 8, -5, 3)
        _line(c, u, w, 0, 8, 5, 3)
    elif kind == "tap":
        # add / remove a tap note: a short note block with a plus above it
        draw_rect(Rect2(c + Vector2(-8, 1) * u, Vector2(16, 7) * u), col)
        _line(c, u, w, -4, -6, 4, -6)
        _line(c, u, w, 0, -10, 0, -2)
    elif kind == "hold":
        # long note: outlined body, solid head block at the bottom, tick at the top
        _frame(c, u, w * 0.8, -5, -9, 5, 9)
        draw_rect(Rect2(c + Vector2(-5, 3) * u, Vector2(10, 6) * u), col)
        _line(c, u, w, -8, -9, 8, -9)
    elif kind == "select":
        # selection box (dashed corners) with a pointer
        _line(c, u, w * 0.8, -9, -9, -4, -9)
        _line(c, u, w * 0.8, -9, -9, -9, -4)
        _line(c, u, w * 0.8, 9, -9, 4, -9)
        _line(c, u, w * 0.8, 9, -9, 9, -4)
        _line(c, u, w * 0.8, -9, 9, -9, 4)
        _poly(c, u, [[-2, -3], [-2, 10], [1, 7], [4, 11], [6, 10], [3, 6], [8, 6]])
    elif kind == "undo":
        _curve(c, u, w, 0.0, 2.0, 7.0, -PI, PI * 0.35)
        _poly(c, u, [[-11.5, 1.5], [-2.5, 1.5], [-7.0, 7.0]])
    elif kind == "redo":
        _curve(c, u, w, 0.0, 2.0, 7.0, PI * 0.65, TAU)
        _poly(c, u, [[11.5, 1.5], [2.5, 1.5], [7.0, 7.0]])
    elif kind == "trash":
        _line(c, u, w, -9, -5, 9, -5)
        _line(c, u, w, -3, -5, -3, -8)
        _line(c, u, w, 3, -5, 3, -8)
        _line(c, u, w, -3, -8, 3, -8)
        _frame(c, u, w * 0.8, -7, -5, 7, 9)
        _line(c, u, w * 0.8, -3, -1, -3, 6)
        _line(c, u, w * 0.8, 3, -1, 3, 6)
    elif kind == "copy":
        _frame(c, u, w * 0.8, -9, -9, 2, 2)
        _frame(c, u, w * 0.8, -3, -3, 9, 9)
    elif kind == "all":
        for i in range(2):
            for j in range(2):
                draw_rect(Rect2(c + Vector2(-8 + i * 9, -8 + j * 9) * u, Vector2(7, 7) * u), col)
    elif kind == "zoom_in" or kind == "zoom_out":
        draw_arc(c + Vector2(-2, -2) * u, 6.5 * u, 0, TAU, 28, col, w, true)
        _line(c, u, w * 1.2, 3, 3, 9, 9)
        _line(c, u, w * 0.9, -5.5, -2, 1.5, -2)
        if kind == "zoom_in":
            _line(c, u, w * 0.9, -2, -5.5, -2, 1.5)
    elif kind == "metro":
        # metronome: tapered body, swinging needle with a weight
        var body := PackedVector2Array()
        body.append(_p(c, u, -4, -9))
        body.append(_p(c, u, 4, -9))
        body.append(_p(c, u, 8, 9))
        body.append(_p(c, u, -8, 9))
        body.append(_p(c, u, -4, -9))
        _path(body, w * 0.9)
        _line(c, u, w, 0, 6, 4, -6)
        draw_circle(_p(c, u, 2.6, -2.0), 1.8 * u, col)
    elif kind == "clock":
        draw_arc(c, 9 * u, 0, TAU, 32, col, w, true)
        _line(c, u, w, 0, 0, 0, -6)
        _line(c, u, w, 0, 0, 5, 3)
    elif kind == "save":
        _frame(c, u, w * 0.9, -8, -8, 8, 8)
        _frame(c, u, w * 0.7, -4, -8, 4, -3)
        draw_rect(Rect2(c + Vector2(-5, 2) * u, Vector2(10, 6) * u), col)
    elif kind == "help":
        _curve(c, u, w, 0.0, -3.0, 4.5, -PI * 1.0, PI * 0.5)
        _line(c, u, w, 0, 1.5, 0, 4)
        draw_circle(_p(c, u, 0, 8.0), 1.4 * u, col)
    elif kind == "check":
        _line(c, u, w * 1.2, -7, 1, -2, 6)
        _line(c, u, w * 1.2, -2, 6, 8, -6)
    elif kind == "info":
        draw_arc(c, 9 * u, 0, TAU, 32, col, w * 0.9, true)
        draw_circle(_p(c, u, 0, -4.5), 1.4 * u, col)
        _line(c, u, w, 0, -1, 0, 6)
    elif kind == "grid":
        _frame(c, u, w * 0.8, -8, -8, 8, 8)
        _line(c, u, w * 0.8, -8, 0, 8, 0)
        _line(c, u, w * 0.8, 0, -8, 0, 8)
    elif kind == "bg":
        # background: two stacked scenery cards
        _frame(c, u, w * 0.85, -5, -9, 9, 5)
        draw_rect(Rect2(c + Vector2(-9, -4) * u, Vector2(14, 13) * u), col)
    elif kind == "video":
        _frame(c, u, w * 0.9, -9, -7, 9, 7)
        _poly(c, u, [[-3, -4], [-3, 4], [4, 0]])
    elif kind == "sparkle":
        _poly(c, u, [[-2, -10], [0.5, -2.5], [8, 0], [0.5, 2.5], [-2, 10], [-4.5, 2.5], [-11, 0], [-4.5, -2.5]])
        _poly(c, u, [[7, -10], [8.2, -7.2], [11, -6], [8.2, -4.8], [7, -2], [5.8, -4.8], [3, -6], [5.8, -7.2]])
    elif kind == "palette":
        draw_circle(_p(c, u, 0.0, -5.0), 4.8 * u, col)
        draw_circle(_p(c, u, -5.5, 4.0), 4.8 * u, col)
        draw_circle(_p(c, u, 5.5, 4.0), 4.8 * u, col)
    elif kind == "text":
        _line(c, u, w * 1.3, -7, -8, 7, -8)
        _line(c, u, w * 1.3, 0, -8, 0, 8)
    elif kind == "picture":
        _frame(c, u, w * 0.85, -9, -8, 9, 8)
        _poly(c, u, [[-8, 7], [-2, -1], [2, 4], [4, 1], [8, 7]])
        draw_circle(_p(c, u, 3.5, -3.5), 2.0 * u, col)
    elif kind == "gif":
        # animation: stacked film frames with a play mark
        _frame(c, u, w * 0.8, -9, -5, 6, 9)
        _line(c, u, w * 0.8, -5, -9, 10, -9)
        _line(c, u, w * 0.8, 10, -9, 10, 5)
        _poly(c, u, [[-4, -1], [-4, 6], [2, 2.5]])
    elif kind == "split":
        # cut the clip at the playhead: line down the middle, two halves apart
        _line(c, u, w, 0, -10, 0, 10)
        _frame(c, u, w * 0.8, -10, -5, -4, 5)
        _frame(c, u, w * 0.8, 4, -5, 10, 5)
    elif kind == "up":
        _line(c, u, w * 1.1, 0, -8, 0, 8)
        _line(c, u, w * 1.1, 0, -8, -7, -1)
        _line(c, u, w * 1.1, 0, -8, 7, -1)
    elif kind == "down":
        _line(c, u, w * 1.1, 0, -8, 0, 8)
        _line(c, u, w * 1.1, 0, 8, -7, 1)
        _line(c, u, w * 1.1, 0, 8, 7, 1)
