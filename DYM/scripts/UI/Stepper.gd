class_name Stepper
extends HBoxContainer
## [-]  value  [+] number field for touch screens (replaces SpinBox, whose drag gesture fought
## with page scrolling). Holding a button repeats. The value can also be typed.

signal value_changed(v: float)

var min_value := 0.0
var max_value := 100.0
var step := 1.0
var value := 0.0
var edit: LineEdit

static func make(mn: float, mx: float, st: float, val: float) -> Stepper:
    var s := Stepper.new()
    s.min_value = mn
    s.max_value = mx
    s.step = st
    s.value = clampf(val, mn, mx)
    return s

func _ready() -> void:
    add_theme_constant_override("separation", 8)
    size_flags_horizontal = Control.SIZE_EXPAND_FILL
    add_child(_button("minus", -1.0))
    edit = LineEdit.new()
    edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
    edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER_DECIMAL
    edit.custom_minimum_size = Vector2(72, 52)
    edit.add_theme_font_override("font", DUI.font("xbold"))
    edit.add_theme_font_size_override("font_size", 20)
    var box := DUI.sb(DUI.card(), 18, 8.0)
    edit.add_theme_stylebox_override("normal", box)
    edit.add_theme_stylebox_override("focus", box)
    edit.add_theme_color_override("font_color", DUI.fg())
    edit.text_submitted.connect(func(t: String): _typed(t))
    edit.focus_exited.connect(func(): _typed(edit.text))
    add_child(edit)
    add_child(_button("plus", 1.0))
    _show()

func _button(icon: String, dir: float) -> Button:
    var b := DUI.tool_btn(icon, "", 52)
    b.pressed.connect(func():
        if not b.has_meta("repeated"):
            _apply(value + dir * step)
        b.remove_meta("repeated"))
    b.button_down.connect(func(): _repeat(b, dir))
    return b

func _repeat(b: Button, dir: float) -> void:
    if b.has_meta("repeated"):
        b.remove_meta("repeated")
    var token := Time.get_ticks_usec()
    b.set_meta("token", token)
    await get_tree().create_timer(0.45).timeout
    while is_instance_valid(b) and b.button_pressed and b.get_meta("token", 0) == token:
        b.set_meta("repeated", true)
        _apply(value + dir * step * 5.0)
        await get_tree().create_timer(0.1).timeout

func _typed(t: String) -> void:
    var s := t.strip_edges().replace(",", ".")
    if s.is_valid_float():
        _apply(s.to_float())
    else:
        _show()

func _apply(v: float) -> void:
    var n := clampf(snappedf(v, step), min_value, max_value)
    var changed_value := absf(n - value) > step * 0.01
    value = n
    _show()
    if changed_value:
        value_changed.emit(value)

## Programmatic change that notifies listeners (like Range.value).
func set_to(v: float) -> void:
    _apply(v)

func _show() -> void:
    if edit == null:
        return
    edit.text = "%.1f" % value if step < 1.0 else str(int(roundf(value)))
