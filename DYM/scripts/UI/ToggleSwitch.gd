class_name ToggleSwitch
extends BaseButton
## A real ON/OFF switch: lime track + check mark when on, grey track + cross when off, so the state
## never depends on colour alone.

func _init() -> void:
    toggle_mode = true
    focus_mode = Control.FOCUS_NONE
    custom_minimum_size = Vector2(78, 50)

func _ready() -> void:
    toggled.connect(func(_on): queue_redraw())
    button_down.connect(queue_redraw)
    button_up.connect(queue_redraw)

func _notification(what: int) -> void:
    if what == NOTIFICATION_SCROLL_BEGIN:
        queue_redraw()

func _draw() -> void:
    var on := button_pressed
    var track := Rect2((size.x - 76.0) * 0.5, (size.y - 42.0) * 0.5, 76.0, 42.0)
    var box := DUI.sb(DUI.LIME_D if on else Color(0.47, 0.49, 0.45), 21, 0.0)
    box.set_border_width_all(3)
    box.border_color = DUI.fg()
    draw_style_box(box, track)
    var cx := track.end.x - 21.0 if on else track.position.x + 21.0
    var c := Vector2(cx, size.y * 0.5)
    draw_circle(c, 17.0 if is_pressed() and get_draw_mode() == DRAW_PRESSED else 15.0, Color.WHITE)
    var ink := DUI.INK
    if on:
        draw_line(c + Vector2(-7, 0), c + Vector2(-2, 5), ink, 4.0, true)
        draw_line(c + Vector2(-2, 5), c + Vector2(7, -5), ink, 4.0, true)
    else:
        draw_line(c + Vector2(-5, -5), c + Vector2(5, 5), ink, 4.0, true)
        draw_line(c + Vector2(-5, 5), c + Vector2(5, -5), ink, 4.0, true)
    if disabled:
        draw_style_box(DUI.sb(Color(DUI.bg().r, DUI.bg().g, DUI.bg().b, 0.6), 21, 0.0), track)
