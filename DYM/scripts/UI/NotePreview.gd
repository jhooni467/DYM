class_name NotePreview
extends Control
## Live preview of the selected note designs (tap, long, held long, lifted long) on the selected
## palette. Uses NoteArt exactly like the game, so what you see here is what you get in play.

func _ready() -> void:
    custom_minimum_size = Vector2(0, 190)
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    Settings.changed.connect(func(_k): queue_redraw())
    set_process(Settings.anim)

var _acc := 0.0

func _process(d: float) -> void:
    _acc += d
    if _acc >= 0.05 and is_visible_in_tree():     # the held-note effect needs ~20 fps, not 60
        _acc = 0.0
        queue_redraw()

func _draw() -> void:
    var pal: Dictionary = DUI.SKINS[Settings.skin] if DUI.SKINS.has(Settings.skin) else DUI.SKINS["classic"]
    var b := StyleBoxFlat.new()
    b.bg_color = pal["bg"]
    b.set_corner_radius_all(22)
    b.anti_aliasing = true
    draw_style_box(b, Rect2(Vector2.ZERO, size))
    var lw := size.x / 4.0
    var cap_h := 24.0
    var h := size.y - cap_h - 12.0
    var ts := NoteArt.tap_style(Settings.tap_style)
    var ls := NoteArt.long_style(Settings.long_style)
    var phase := float(Time.get_ticks_msec()) / 1000.0
    for i in range(1, 4):
        draw_rect(Rect2(i * lw - 1, 10, 2, h), pal["lane"])
    draw_rect(Rect2(8, 10 + h - 4, size.x - 16, 4), pal["line"])
    NoteArt.draw_tap(self, Rect2(lw * 0 + 8, 10 + h * 0.55, lw - 16, 34), ts, pal, NoteArt.NORMAL)
    var long_h := h - 12.0
    NoteArt.draw_long(self, Rect2(lw * 1 + 8, 16, lw - 16, long_h), 34.0, ls, pal, NoteArt.NORMAL, phase, 36.0, ts)
    NoteArt.draw_long(self, Rect2(lw * 2 + 8, 16, lw - 16, long_h), 34.0, ls, pal, NoteArt.ACTIVE, phase, 36.0, ts)
    NoteArt.draw_long(self, Rect2(lw * 3 + 8, 16, lw - 16, long_h), 34.0, ls, pal, NoteArt.INACTIVE, phase, 36.0, ts)
    var f := DUI.font("bold")
    var caps := [I18n.t("skin.tap"), I18n.t("skin.long"), I18n.t("skin.held"), I18n.t("skin.lifted")]
    for i in 4:
        draw_string(f, Vector2(i * lw, size.y - 10), caps[i], HORIZONTAL_ALIGNMENT_CENTER, lw, 14, pal["note"])
