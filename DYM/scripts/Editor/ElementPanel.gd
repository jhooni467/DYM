class_name ElementPanel
extends Control
## Full-screen editor of ONE element, the same structure for every type:
##   [x cancel]  title  [done]  /  (text field)  /  live preview (drag to place)  /  grouped options
## Cancel restores the element exactly (and removes it if it was just added).
## Text: the field sits fixed at the top, so nothing moves under the finger when the keyboard opens;
## tapping the field again reopens a closed keyboard; touching elsewhere releases focus.

signal done

const SWATCHES := ["ffffff", "151815", "ee3b3b", "ff9a2e", "ffe14e", "3ecf6a", "2bd4e0", "3a6bff", "7a4dff", "ff4fb0"]

var editor                         # VisualEditor
var element: Dictionary = {}
var is_new := false
var field: TextEdit = null
var stage_box: Control
var screen: Control
var back: StageView
var lanes: Control
var front: StageView
var body: VBoxContainer
var _snapshot: Dictionary = {}
var _t := 0.0
var _drag := false
var _from := Vector2.ZERO
var _x0 := 0.0
var _y0 := 0.0

func _ready() -> void:
    _snapshot = element.duplicate()
    var app = editor.app
    var bg := ColorRect.new()
    bg.color = DUI.bg()
    add_child(bg)
    bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var m := MarginContainer.new()
    add_child(m)
    m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    m.add_theme_constant_override("margin_left", 14)
    m.add_theme_constant_override("margin_right", 14)
    m.add_theme_constant_override("margin_top", int(app.top_inset) + 8)
    m.add_theme_constant_override("margin_bottom", int(app.bot_inset) + 8)
    var v := VBoxContainer.new()
    v.add_theme_constant_override("separation", 10)
    m.add_child(v)
    var head := HBoxContainer.new()
    head.add_theme_constant_override("separation", 12)
    var no := DUI.tool_btn("x", I18n.t("common.cancel"), 50)
    no.pressed.connect(DUI.debounced(cancel))
    head.add_child(no)
    var title := DUI.lbl(I18n.t("panel." + str(element["type"])), 22)
    title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    title.clip_text = true
    head.add_child(title)
    var ok := DUI.tool_btn("check", I18n.t("common.done"), 50, true)
    ok.pressed.connect(DUI.debounced(accept))
    head.add_child(ok)
    v.add_child(head)
    if element["type"] == "text":
        field = TextEdit.new()
        field.text = str(element["text"])
        field.placeholder_text = I18n.t("visual.text_ph")
        field.custom_minimum_size = Vector2(0, 76)
        field.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
        field.add_theme_font_override("font", DUI.font("bold"))
        field.add_theme_font_size_override("font_size", 19)
        field.add_theme_stylebox_override("normal", DUI.sb(DUI.card(), 18, 12.0))
        field.add_theme_stylebox_override("focus", DUI.sb(DUI.card(), 18, 12.0))
        field.add_theme_color_override("font_color", DUI.fg())
        field.add_theme_color_override("caret_color", DUI.fg())
        field.text_changed.connect(func():
            if field.text.length() > 200:
                field.text = field.text.left(200)
            element["text"] = field.text
            _redraw())
        field.gui_input.connect(_field_input)
        v.add_child(field)
    stage_box = Control.new()
    stage_box.custom_minimum_size = Vector2(0, 250)
    stage_box.resized.connect(_layout)
    v.add_child(stage_box)
    screen = Control.new()
    screen.clip_contents = true
    stage_box.add_child(screen)
    back = StageView.new()
    lanes = Control.new()
    lanes.mouse_filter = Control.MOUSE_FILTER_IGNORE
    lanes.draw.connect(func(): editor.draw_lanes(lanes, _palette()))
    front = StageView.new()
    front.back = false
    front.tex_cache = back.tex_cache
    for c in [back, lanes, front]:
        screen.add_child(c)
        c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var touch := Control.new()
    screen.add_child(touch)
    touch.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    touch.gui_input.connect(_drag_input)
    var sc := SwipeScroll.new()
    sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
    v.add_child(sc)
    body = VBoxContainer.new()
    body.add_theme_constant_override("separation", 10)
    body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    sc.add_child(body)
    _build()
    _layout.call_deferred()

func _palette() -> Dictionary:
    return VisualEvents.palette(editor.base_palette(), _active())

func _active() -> Array:
    var spb: float = editor.spb()
    return VisualEvents.active(editor.events, _t, editor.offset(), spb, Music.duration())

## The preview shows the element settled (after its entrance), at the playhead when it is inside it.
func _preview_time() -> float:
    var spb: float = editor.spb()
    var s := VisualEvents.start_s(element, editor.offset(), spb)
    var f := VisualEvents.end_s(element, editor.offset(), spb, Music.duration())
    var lo := s + minf(maxf(float(element["fade_in"]), VisualEvents.ANIM_S), (f - s) * 0.5)
    var hi := f - minf(maxf(float(element["fade_out"]), VisualEvents.ANIM_S), (f - s) * 0.5)
    return clampf(Music.time(), lo, maxf(hi, lo))

func _layout() -> void:
    var view := get_viewport_rect().size
    var ratio := view.x / maxf(view.y, 1.0)
    var h := stage_box.size.y
    var w := minf(h * ratio, stage_box.size.x)
    screen.size = Vector2(w, w / maxf(ratio, 0.1))
    screen.position = (stage_box.size - screen.size) * 0.5
    _redraw()

func _redraw() -> void:
    if back == null or screen.size.x < 2.0:
        return
    _t = _preview_time()
    var act := _active()
    var pal := _palette()
    for st in [back, front]:
        st.offset_s = editor.offset()
        st.spb = editor.spb()
    back.base_color = pal["bg"]
    back.show_time(act, _t, false)
    front.show_time(act, _t, false)
    lanes.queue_redraw()

## A closed keyboard stays closed while the field keeps focus; give focus again to reopen it.
func _field_input(ev: InputEvent) -> void:
    if ev is InputEventMouseButton and not ev.pressed and field.has_focus() and DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD) and DisplayServer.virtual_keyboard_get_height() == 0:
        field.release_focus()
        field.grab_focus()

func _input(ev: InputEvent) -> void:
    if field != null and field.has_focus() and ev is InputEventMouseButton and ev.pressed and not field.get_global_rect().has_point(ev.position):
        _unfocus()

func _unfocus() -> void:
    if field != null and field.has_focus():
        field.release_focus()
        if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
            DisplayServer.virtual_keyboard_hide()

## Android back: first closes the keyboard, then cancels the panel.
func handle_back() -> void:
    if field != null and field.has_focus():
        _unfocus()
    else:
        cancel()

func _drag_input(ev: InputEvent) -> void:
    var type: String = element["type"]
    if type == "color" or type == "effect":
        return
    if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
        _drag = ev.pressed
        _from = ev.position
        _x0 = float(element["x"])
        _y0 = float(element["y"])
    elif ev is InputEventMouseMotion and _drag:
        var d: Vector2 = ev.position - _from
        element["x"] = clampf(_x0 + d.x / maxf(screen.size.x, 1.0), -1.0, 2.0)
        element["y"] = clampf(_y0 + d.y / maxf(screen.size.y, 1.0), -1.0, 2.0)
        _redraw()

func accept() -> void:
    _unfocus()
    if element["type"] == "text" and str(element["text"]).strip_edges() == "":
        if is_new:
            VisualEvents.remove_clip(editor.events, int(element["id"]))
        else:
            element["text"] = _snapshot["text"]
    editor.panel_closed(element, _snapshot, is_new, true)
    done.emit()
    queue_free()

func cancel() -> void:
    _unfocus()
    if is_new:
        VisualEvents.remove_clip(editor.events, int(element["id"]))
    else:
        for k in _snapshot.keys():
            element[k] = _snapshot[k]
    editor.panel_closed(element, _snapshot, is_new, false)
    done.emit()
    queue_free()

# ---- options -------------------------------------------------------------------------------------
func _apply(key: String, value: Variant) -> void:
    element[key] = value
    if key == "preset" and str(element.get("asset", "")) != "":
        element["asset"] = ""          # choosing a built-in backdrop replaces the imported one
        _rebuild.call_deferred()
    _redraw()

func _section(title_key: String) -> VBoxContainer:
    var p := DUI.panel(DUI.card(), 22, 14.0)
    var v := VBoxContainer.new()
    v.add_theme_constant_override("separation", 8)
    p.add_child(v)
    v.add_child(DUI.lbl(I18n.t(title_key), 17, DUI.fg(), "xbold"))
    body.add_child(p)
    return v

func _choice(v: VBoxContainer, label_key: String, key: String, values: Array, prefix: String, cols: int) -> void:
    var labels := {}
    for x in values:
        labels[x] = I18n.t(prefix + str(x))
    if label_key != "":
        v.add_child(DUI.lbl(I18n.t(label_key), 15))
    v.add_child(DUI.options(values, element[key], labels, "", cols, func(o): _apply(key, o)))

func _range(v: VBoxContainer, label_key: String, key: String, mn: float, mx: float, step: float) -> void:
    v.add_child(DUI.lbl(I18n.t(label_key), 15))
    v.add_child(DUI.slider(mn, mx, step, float(element[key]), func(x): _apply(key, int(x) if key == "size" else x)))

func _number(v: VBoxContainer, label_key: String, key: String, mn: float, mx: float, step: float) -> void:
    v.add_child(DUI.wrap(DUI.lbl(I18n.t(label_key), 15)))
    var s := Stepper.make(mn, mx, step, float(element[key]))
    s.value_changed.connect(func(x): _apply(key, x))
    v.add_child(s)

func _switch(v: VBoxContainer, label_key: String, key: String) -> void:
    v.add_child(DUI.switch_row(I18n.t(label_key), bool(element[key]), func(on): _apply(key, on)))

## Quick swatches plus the full picker.
func _color(v: VBoxContainer, key: String) -> void:
    var row := HFlowContainer.new()
    row.add_theme_constant_override("h_separation", 6)
    row.add_theme_constant_override("v_separation", 6)
    v.add_child(row)
    var custom := DUI.btn(I18n.t("color.custom"), "dark", 52, 16)
    custom.pressed.connect(DUI.debounced(func():
        _unfocus()
        var pk := ColorPickerPanel.open(self, editor.app, str(element[key]), func(hex): _apply(key, hex))
        pk.closed.connect(func(): _rebuild.call_deferred())))
    v.add_child(custom)
    for hex in SWATCHES:
        var c := OptionCard.new()
        c.preview = "color"
        c.value = hex
        c.chosen = str(element[key]).to_lower() == hex
        c.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
        row.add_child(c)
        c.pressed.connect(func():
            _apply(key, hex)
            for other in row.get_children():
                other.chosen = other == c
                other.queue_redraw())

func _rebuild() -> void:
    for c in body.get_children():
        c.queue_free()
    _build()
    _redraw()

func _media_button(v: VBoxContainer, text_key: String) -> void:
    var b := DUI.btn(I18n.t(text_key), "lime", 52, 16)
    b.pressed.connect(DUI.debounced(func(): editor.pick_media(int(element["id"]))))
    v.add_child(b)

## Called by the editor when a new file was imported for this element.
func media_changed() -> void:
    back.tex_cache.clear()
    _rebuild()

func _placement(overlay: bool) -> void:
    var v := _section("panel.place")
    var lo := 0.0 if overlay else -0.5
    var hi := 1.0 if overlay else 0.5
    _range(v, "visual.pos_x", "x", lo, hi, 0.01)
    _range(v, "visual.pos_y", "y", lo, hi, 0.01)

func _build() -> void:
    var type: String = element["type"]
    if type == "bg":
        var v := _section("panel.content")
        _choice(v, "visual.preset", "preset", VisualEvents.PRESETS, "preset.", 3)
        v.add_child(DUI.lbl(I18n.t("visual.color_bg"), 15))
        _color(v, "color")
        _media_button(v, "visual.own_media")
        if str(element["asset"]) != "":
            var clear := DUI.btn(I18n.t("visual.no_media"), "chip", 48, 16)
            clear.pressed.connect(func():
                _apply("asset", "")
                _rebuild.call_deferred())
            v.add_child(clear)
            var p := _section("panel.place")
            _choice(p, "visual.fit", "fit", ["cover", "contain"], "fit.", 2)
            _range(p, "visual.scale", "scale", 0.5, 3.0, 0.05)
            _range(p, "visual.pos_x", "x", -0.5, 0.5, 0.01)
            _range(p, "visual.pos_y", "y", -0.5, 0.5, 0.01)
    elif type == "image" or type == "video" or type == "gif":
        var v := _section("panel.content")
        _media_button(v, "visual.change_" + type)
        if type != "image":
            _switch(v, "visual.loop", "loop")
            v.add_child(DUI.wrap(DUI.dim(I18n.t("visual.video_note"))))
        var p := _section("panel.place")
        _range(p, "visual.width", "scale", 0.1, 2.0, 0.05)
        _range(p, "visual.pos_x", "x", 0.0, 1.0, 0.01)
        _range(p, "visual.pos_y", "y", 0.0, 1.0, 0.01)
        _range(p, "visual.rotation", "rot", -180, 180, 5)
        _switch(p, "visual.front", "front")
    elif type == "text":
        var v := _section("panel.look")
        _choice(v, "visual.font", "font", ["xbold", "bold", "regular", "serif", "mono"], "font.", 3)
        _range(v, "visual.size", "size", 14, 96, 1)
        v.add_child(DUI.lbl(I18n.t("visual.color"), 15))
        _color(v, "color")
        _choice(v, "visual.align", "align", ["left", "center", "right"], "align.", 3)
        _switch(v, "visual.outline", "outline")
        var an := _section("panel.anim")
        _choice(an, "visual.anim_in", "anim_in", VisualEvents.ANIMS, "anim.", 2)
        _choice(an, "visual.anim_out", "anim_out", VisualEvents.ANIMS, "anim.", 2)
        _placement(true)
    elif type == "effect":
        var v := _section("panel.content")
        _choice(v, "", "kind", VisualEvents.EFFECTS, "fx.", 3)
        _range(v, "visual.intensity", "intensity", 0.0, 1.0, 0.05)
        v.add_child(DUI.lbl(I18n.t("visual.color"), 15))
        _color(v, "color")
    elif type == "color":
        var v := _section("panel.content")
        _choice(v, "visual.target", "target", VisualEvents.TARGETS, "target.", 3)
        _color(v, "color")
        v.add_child(DUI.wrap(DUI.dim(I18n.t("visual.color_note"))))
    var tm := _section("panel.time")
    _number(tm, "visual.start", "b", 0, 100000, 0.25)
    _number(tm, "visual.length", "d", 0, 100000, 0.5)
    _range(tm, "visual.opacity", "alpha", 0.0, 1.0, 0.05)
    if not (type == "effect" and str(element["kind"]) == "flash"):
        _range(tm, "visual.fade_in", "fade_in", 0.0, 4.0, 0.1)
        _range(tm, "visual.fade_out", "fade_out", 0.0, 4.0, 0.1)
