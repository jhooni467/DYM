class_name ColorPickerPanel
extends Control
## Full-screen colour picker, reusable anywhere: hue ring + square, HEX, RGB, saved and recent
## colours. The caller gets every change live; Cancel restores the original.

signal closed

var app
var original := "ffffff"
var current := Color.WHITE
var on_change: Callable
var wheel: HueWheel
var hex_edit: LineEdit
var swatch: ColorRect
var rgb_sliders: Array = []
var rgb_labels: Array = []
var saved_box: HFlowContainer
var recent_box: HFlowContainer
var _sync := false

static func open(host: Control, app_ref, hex: String, cb: Callable) -> ColorPickerPanel:
    var p := ColorPickerPanel.new()
    p.app = app_ref
    p.original = hex if Color.html_is_valid(hex) else "ffffff"
    p.on_change = cb
    host.add_child(p)
    p.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    return p

func _ready() -> void:
    current = Color(original)
    var bg := ColorRect.new()
    bg.color = DUI.bg()
    add_child(bg)
    bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var m := MarginContainer.new()
    add_child(m)
    m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    m.add_theme_constant_override("margin_left", 16)
    m.add_theme_constant_override("margin_right", 16)
    m.add_theme_constant_override("margin_top", int(app.top_inset) + 8)
    m.add_theme_constant_override("margin_bottom", int(app.bot_inset) + 8)
    var v := VBoxContainer.new()
    v.add_theme_constant_override("separation", 10)
    m.add_child(v)
    var head := HBoxContainer.new()
    head.add_theme_constant_override("separation", 12)
    var no := DUI.tool_btn("x", I18n.t("common.cancel"), 50)
    no.pressed.connect(cancel)
    head.add_child(no)
    var title := DUI.lbl(I18n.t("color.title"), 22)
    title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    head.add_child(title)
    swatch = ColorRect.new()
    swatch.custom_minimum_size = Vector2(50, 50)
    head.add_child(swatch)
    var ok := DUI.tool_btn("check", I18n.t("common.done"), 50, true)
    ok.pressed.connect(accept)
    head.add_child(ok)
    v.add_child(head)
    # the wheel stays outside the scroll area so dragging on it never scrolls
    wheel = HueWheel.new()
    wheel.changed.connect(func(c): _set_color(c, "wheel"))
    v.add_child(wheel)
    var sc := SwipeScroll.new()
    sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
    v.add_child(sc)
    var body := VBoxContainer.new()
    body.add_theme_constant_override("separation", 8)
    body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    sc.add_child(body)
    var hexrow := HBoxContainer.new()
    hexrow.add_theme_constant_override("separation", 8)
    hexrow.add_child(DUI.lbl("HEX", 16))
    hex_edit = LineEdit.new()
    hex_edit.max_length = 7
    hex_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    hex_edit.custom_minimum_size = Vector2(0, 50)
    hex_edit.add_theme_font_override("font", DUI.font("xbold"))
    hex_edit.add_theme_font_size_override("font_size", 19)
    hex_edit.add_theme_stylebox_override("normal", DUI.sb(DUI.card(), 18, 12.0))
    hex_edit.add_theme_stylebox_override("focus", DUI.sb(DUI.card(), 18, 12.0))
    hex_edit.add_theme_color_override("font_color", DUI.fg())
    hex_edit.text_changed.connect(func(t: String): _typed_hex(t))
    hexrow.add_child(hex_edit)
    body.add_child(hexrow)
    for i in 3:
        var row := HBoxContainer.new()
        row.add_theme_constant_override("separation", 8)
        var l := DUI.lbl("", 16)
        l.custom_minimum_size = Vector2(56, 0)
        l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
        row.add_child(l)
        var s := DUI.slider(0, 255, 1, 0, func(_x): _from_rgb())
        row.add_child(s)
        rgb_sliders.append(s)
        rgb_labels.append(l)
        body.add_child(row)
    body.add_child(DUI.lbl(I18n.t("color.saved"), 16))
    saved_box = HFlowContainer.new()
    body.add_child(saved_box)
    var add := DUI.btn(I18n.t("color.save"), "chip", 48, 16)
    add.pressed.connect(DUI.debounced(_save_current))
    body.add_child(add)
    body.add_child(DUI.lbl(I18n.t("color.recent"), 16))
    recent_box = HFlowContainer.new()
    body.add_child(recent_box)
    _fill_swatches()
    _set_color(current, "init")

func _chip(hex: String) -> OptionCard:
    var c := OptionCard.new()
    c.preview = "color"
    c.value = hex
    c.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
    c.pressed.connect(func(): _set_color(Color(hex), "swatch"))
    return c

func _fill_swatches() -> void:
    for box in [saved_box, recent_box]:
        for old in box.get_children():
            old.queue_free()
    for hex in Settings.saved_colors:
        saved_box.add_child(_chip(str(hex)))
    for hex in Settings.recent_colors:
        recent_box.add_child(_chip(str(hex)))

func _save_current() -> void:
    Settings.update("saved_colors", ColorPickerPanel.pushed(Settings.saved_colors, current.to_html(false), 18))
    _fill_swatches()

## Newest first, without duplicates, at most `limit` entries.
static func pushed(list: Array, hex: String, limit: int) -> Array:
    var out: Array = [hex]
    for x in list:
        if str(x) != hex and out.size() < limit:
            out.append(str(x))
    return out

func _from_rgb() -> void:
    if _sync:
        return
    _set_color(Color(rgb_sliders[0].value / 255.0, rgb_sliders[1].value / 255.0, rgb_sliders[2].value / 255.0), "rgb")

func _typed_hex(t: String) -> void:
    if _sync:
        return
    var h := t.strip_edges().trim_prefix("#")
    if h.length() == 6 and Color.html_is_valid(h):
        _set_color(Color(h), "hex")

func _set_color(c: Color, source: String) -> void:
    current = c
    _sync = true
    if source != "wheel":
        wheel.set_color(c)
    var parts := [c.r, c.g, c.b]
    var names := ["R", "G", "B"]
    for i in 3:
        var value := int(roundf(parts[i] * 255.0))
        if source != "rgb":
            rgb_sliders[i].set_value_no_signal(value)
            rgb_sliders[i].queue_redraw()
        rgb_labels[i].text = "%s %d" % [names[i], value]
    if source != "hex":
        hex_edit.text = "#" + c.to_html(false)
    swatch.color = c
    _sync = false
    if source != "init":
        on_change.call(c.to_html(false))

func accept() -> void:
    Settings.update("recent_colors", ColorPickerPanel.pushed(Settings.recent_colors, current.to_html(false), 12))
    closed.emit()
    queue_free()

func cancel() -> void:
    on_change.call(original)
    closed.emit()
    queue_free()
