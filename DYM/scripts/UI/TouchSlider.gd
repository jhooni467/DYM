class_name TouchSlider
extends Range
## Thick, rounded slider for touch screens. The value only changes on a horizontal drag or a clean
## tap; a vertical swipe that starts on it scrolls the page instead (Godot's HSlider jumped to the
## finger on touch-down, so scrolling Settings silently changed values).

signal drag_started
signal drag_ended(value_has_changed: bool)

const PAD := 16.0
const IDLE := 0
const UNDECIDED := 1
const DRAGGING := 2
const SCROLLING := 3

var _state := IDLE
var _from := Vector2.ZERO
var _v0 := 0.0

func _init() -> void:
    custom_minimum_size = Vector2(0, 52)
    size_flags_horizontal = Control.SIZE_EXPAND_FILL
    mouse_filter = Control.MOUSE_FILTER_PASS

func _ready() -> void:
    value_changed.connect(func(_v): queue_redraw())
    changed.connect(queue_redraw)

func _set_from(x: float) -> void:
    var f := clampf((x - PAD) / maxf(size.x - PAD * 2.0, 1.0), 0.0, 1.0)
    value = min_value + f * (max_value - min_value)
    queue_redraw()

func _gui_input(ev: InputEvent) -> void:
    if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
        if ev.pressed:
            _state = UNDECIDED
            _from = ev.position
            _v0 = value
        else:
            if _state == UNDECIDED:          # a tap
                drag_started.emit()
                _set_from(ev.position.x)
                drag_ended.emit(value != _v0)
            elif _state == DRAGGING:
                drag_ended.emit(value != _v0)
                accept_event()
            _state = IDLE
    elif ev is InputEventMouseMotion and (_state == UNDECIDED or _state == DRAGGING):
        var d: Vector2 = ev.position - _from
        if _state == UNDECIDED:
            if absf(d.x) > 10.0 and absf(d.x) > absf(d.y):
                _state = DRAGGING
                drag_started.emit()
            elif absf(d.y) > 14.0:
                _state = SCROLLING
        if _state == DRAGGING:
            _set_from(ev.position.x)
            accept_event()

func _notification(what: int) -> void:
    if what == NOTIFICATION_SCROLL_BEGIN and _state == UNDECIDED:
        _state = SCROLLING

func _draw() -> void:
    var cy := size.y * 0.5
    var f := 0.0
    if max_value > min_value:
        f = clampf((value - min_value) / (max_value - min_value), 0.0, 1.0)
    var x := PAD + f * (size.x - PAD * 2.0)
    var fg := DUI.fg()
    draw_style_box(DUI.sb(Color(fg.r, fg.g, fg.b, 0.22), 7, 0.0), Rect2(PAD - 7.0, cy - 7.0, size.x - PAD * 2.0 + 14.0, 14.0))
    draw_style_box(DUI.sb(fg, 7, 0.0), Rect2(PAD - 7.0, cy - 7.0, x - PAD + 14.0, 14.0))
    draw_circle(Vector2(x, cy), 16.0 if _state == DRAGGING else 14.0, fg)
    draw_circle(Vector2(x, cy), 8.0, DUI.LIME)
