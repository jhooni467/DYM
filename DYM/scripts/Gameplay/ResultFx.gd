class_name ResultFx
extends Control
## Victory confetti: two bursts from the bottom corners plus a light shower, ~3 seconds, then it
## removes itself. Never takes input.

const COUNT := 90
const LIFE := 3.2
const COLORS := [Color("b4d84a"), Color("eaf9d6"), Color("151815"), Color("ffffff"), Color("f2c14e")]

var _pieces: Array = []
var _age := 0.0

func _ready() -> void:
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var area := get_parent_area_size()
    for i in COUNT:
        var side := i % 3
        var pos := Vector2(randf_range(0.0, area.x), randf_range(-area.y * 0.4, 0.0))
        var vel := Vector2(randf_range(-40.0, 40.0), randf_range(80.0, 220.0))
        if side < 2:
            pos = Vector2(0.0 if side == 0 else area.x, area.y * 0.85)
            vel = Vector2(randf_range(60.0, 320.0) * (1.0 if side == 0 else -1.0), randf_range(-900.0, -420.0))
        _pieces.append({"p": pos, "v": vel, "a": randf() * TAU, "s": randf_range(-7.0, 7.0), "c": COLORS[i % COLORS.size()], "w": randf_range(7.0, 12.0)})

func _process(delta: float) -> void:
    _age += delta
    if _age > LIFE:
        queue_free()
        return
    for c in _pieces:
        var v: Vector2 = c["v"]
        v.y += 620.0 * delta
        v *= pow(0.35, delta)          # air drag
        v.y = minf(v.y, 260.0)
        c["v"] = v
        c["p"] += v * delta
        c["a"] += c["s"] * delta
    queue_redraw()

func _draw() -> void:
    var alpha := clampf((LIFE - _age) / 0.8, 0.0, 1.0)
    for c in _pieces:
        var col: Color = c["c"]
        col.a = alpha
        draw_set_transform(c["p"], c["a"], Vector2(1.0, absf(cos(float(c["a"]) * 1.7)) * 0.8 + 0.2))
        draw_rect(Rect2(-float(c["w"]) * 0.5, -3.0, c["w"], 6.0), col)
    draw_set_transform(Vector2.ZERO)
