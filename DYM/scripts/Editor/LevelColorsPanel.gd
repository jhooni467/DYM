class_name LevelColorsPanel
extends Control
## Colours of everything that is played: background, lanes, hit line, notes, long notes and hit
## effects. These are the level's own colours; the app's lime theme is never applied to them.

const PARTS := ["bg", "lane", "line", "note", "long"]

var editor
var before: Dictionary = {}
var hex: Dictionary = {}
var sample: Control
var body: VBoxContainer

func _ready() -> void:
    before = editor.level.get("colors", {}).duplicate()
    hex = LevelColors.hex_of(editor.level, Settings.skin)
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
    no.pressed.connect(DUI.debounced(handle_back))
    head.add_child(no)
    var title := DUI.lbl(I18n.t("visual.level_colors"), 22)
    title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    head.add_child(title)
    var ok := DUI.tool_btn("check", I18n.t("common.done"), 50, true)
    ok.pressed.connect(DUI.debounced(accept))
    head.add_child(ok)
    v.add_child(head)
    sample = Control.new()
    sample.custom_minimum_size = Vector2(0, 170)
    sample.draw.connect(_draw_sample)
    v.add_child(sample)
    var sc := SwipeScroll.new()
    sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
    v.add_child(sc)
    body = VBoxContainer.new()
    body.add_theme_constant_override("separation", 10)
    body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    sc.add_child(body)
    _build()

func _build() -> void:
    for c in body.get_children():
        c.queue_free()
    body.add_child(DUI.lbl(I18n.t("visual.presets"), 16))
    var labels := {}
    for k in LevelColors.PRESETS.keys():
        labels[k] = I18n.t("skin.palette_" + str(k))
    body.add_child(DUI.options(LevelColors.PRESETS.keys(), "", labels, "palette", 3, func(o):
        hex = LevelColors.PRESETS[o].duplicate()
        _changed()
        _build.call_deferred()))
    for part in PARTS:
        _row(part)
    var auto: bool = str(hex.get("hit", "")) == ""
    body.add_child(DUI.switch_row(I18n.t("visual.hit_auto"), auto, func(on):
        hex["hit"] = "" if on else str(hex["note"])
        _changed()
        _build.call_deferred()))
    if not auto:
        _row("hit")

func _row(part: String) -> void:
    var row := HBoxContainer.new()
    row.add_theme_constant_override("separation", 10)
    var l := DUI.wrap(DUI.lbl(I18n.t("target." + part), 17))
    l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    l.size_flags_vertical = Control.SIZE_FILL
    row.add_child(l)
    var chip := OptionCard.new()
    chip.preview = "color"
    chip.value = str(hex[part])
    chip.size_flags_horizontal = Control.SIZE_SHRINK_END
    row.add_child(chip)
    chip.pressed.connect(DUI.debounced(func():
        var pk := ColorPickerPanel.open(self, editor.app, str(hex[part]), func(h):
            hex[part] = h
            _changed())
        pk.closed.connect(func(): _build.call_deferred())))
    body.add_child(row)

func _changed() -> void:
    editor.set_level_colors(hex.duplicate())
    sample.queue_redraw()

## A held long note, a tap note and a hit ring exactly as the game colours them.
func _draw_sample() -> void:
    var pal := LevelColors.palette(hex)
    var w := sample.size.x
    var h := sample.size.y
    sample.draw_style_box(DUI.sb(pal["bg"], 20, 0.0), Rect2(0, 0, w, h))
    var lw := w / 4.0
    for i in range(1, 4):
        sample.draw_rect(Rect2(i * lw - 1, 8, 2, h - 16), pal["lane"])
    sample.draw_rect(Rect2(8, h - 34, w - 16, 4), pal["line"])
    NoteArt.draw_tap(sample, Rect2(lw * 0.5 - 30, h - 70, 60, 38), Settings.tap_style, pal, NoteArt.NORMAL)
    NoteArt.draw_long(sample, Rect2(lw * 1.5 - 30, 12, 60, h - 44), 38.0, Settings.long_style, pal, NoteArt.NORMAL, 0.0, 34.0, Settings.tap_style)
    NoteArt.draw_long(sample, Rect2(lw * 2.5 - 30, 12, 60, h - 44), 38.0, Settings.long_style, pal, NoteArt.ACTIVE, 0.3, 34.0, Settings.tap_style)
    var fx: Color = pal["fx"]
    var ring := DUI.sb(Color(fx.r, fx.g, fx.b, 0.25), 18, 0.0)
    ring.set_border_width_all(4)
    ring.border_color = fx
    sample.draw_style_box(ring, Rect2(lw * 3.5 - 36, h - 62, 72, 44))

func accept() -> void:
    editor.colors_closed(before, true)
    queue_free()

func handle_back() -> void:
    editor.colors_closed(before, false)
    queue_free()
