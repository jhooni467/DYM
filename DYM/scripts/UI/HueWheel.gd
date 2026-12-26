class_name HueWheel
extends Control
## Hue ring with a saturation (left-right) / brightness (up-down) square inside.

signal changed(c: Color)

var h := 0.0
var s := 1.0
var v := 1.0
var _mode := ""

func _init() -> void:
    custom_minimum_size = Vector2(236, 236)
    size_flags_horizontal = Control.SIZE_SHRINK_CENTER
    mouse_filter = Control.MOUSE_FILTER_STOP

func set_color(c: Color) -> void:
    if c.s > 0.001 and c.v > 0.001:
        h = c.h
    s = c.s
    v = c.v
    queue_redraw()

func color() -> Color:
    return Color.from_hsv(h, s, v)

func _outer() -> float:
    return minf(size.x, size.y) * 0.5 - 2.0

func _square() -> Rect2:
    var side := (_outer() - 30.0) * 1.38
    return Rect2(size * 0.5 - Vector2(side, side) * 0.5, Vector2(side, side))

func _gui_input(ev: InputEvent) -> void:
    if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
        if ev.pressed:
            var d: float = ev.position.distance_to(size * 0.5)
            if d > _outer() - 34.0 and d < _outer() + 14.0:
                _mode = "hue"
            elif _square().grow(10.0).has_point(ev.position):
                _mode = "sv"
            else:
                _mode = ""
            _apply(ev.position)
        else:
            _mode = ""
        accept_event()
    elif ev is InputEventMouseMotion and _mode != "":
        _apply(ev.position)
        accept_event()

func _apply(p: Vector2) -> void:
    if _mode == "hue":
        h = fposmod((p - size * 0.5).angle() / TAU, 1.0)
    elif _mode == "sv":
        var q := _square()
        s = clampf((p.x - q.position.x) / q.size.x, 0.0, 1.0)
        v = 1.0 - clampf((p.y - q.position.y) / q.size.y, 0.0, 1.0)
    else:
        return
    queue_redraw()
    changed.emit(color())

func _draw() -> void:
    var c := size * 0.5
    var r := _outer() - 13.0
    for i in 90:
        draw_arc(c, r, TAU * i / 90.0, TAU * (i + 1.2) / 90.0, 4, Color.from_hsv(i / 90.0, 1.0, 1.0), 26.0, true)
    var q := _square()
    var pts := PackedVector2Array([q.position, Vector2(q.end.x, q.position.y), q.end, Vector2(q.position.x, q.end.y)])
    var pure := Color.from_hsv(h, 1.0, 1.0)
    draw_polygon(pts, PackedColorArray([Color.WHITE, pure, pure, Color.WHITE]))
    draw_polygon(pts, PackedColorArray([Color(0, 0, 0, 0), Color(0, 0, 0, 0), Color.BLACK, Color.BLACK]))
    var hp := c + Vector2.from_angle(h * TAU) * r
    draw_circle(hp, 14.0, Color.WHITE)
    draw_circle(hp, 9.0, pure)
    var sp := q.position + Vector2(s * q.size.x, (1.0 - v) * q.size.y)
    draw_circle(sp, 12.0, Color.WHITE if v < 0.55 else Color.BLACK)
    draw_circle(sp, 8.0, color())
