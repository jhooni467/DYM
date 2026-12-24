class_name OptionCard
extends BaseButton
## One choice in an OptionPicker: a preview (note design, palette, theme) plus its name. The chosen
## card has a thick dark ring and a check badge; the others a thin faint outline.

var value: Variant
var title := ""
var preview := ""       # "" | "tap" | "long" | "palette" | "theme"
var chosen := false

func _init() -> void:
    focus_mode = Control.FOCUS_NONE
    size_flags_horizontal = Control.SIZE_EXPAND_FILL

func _ready() -> void:
    custom_minimum_size = Vector2(96, 64 if preview == "" else 128)
    if preview == "color":
        custom_minimum_size = Vector2(54, 54)
    button_down.connect(queue_redraw)
    button_up.connect(queue_redraw)

func _notification(what: int) -> void:
    if what == NOTIFICATION_SCROLL_BEGIN:
        queue_redraw()

func _palette(name: String) -> Dictionary:
    return DUI.SKINS[name] if DUI.SKINS.has(name) else DUI.SKINS[Settings.skin]

func _draw() -> void:
    var r := Rect2(Vector2.ZERO, size)
    if get_draw_mode() == DRAW_PRESSED or get_draw_mode() == DRAW_HOVER_PRESSED:
        r = r.grow(-3.0)
    var fg := DUI.fg()
    if preview == "color":
        var mid := r.size * 0.5
        draw_circle(mid, minf(mid.x, mid.y) - 2.0, fg if chosen else Color(fg.r, fg.g, fg.b, 0.25))
        draw_circle(mid, minf(mid.x, mid.y) - 6.0, Color(str(value)))
        if chosen:
            var ink := DUI.INK if Color(str(value)).get_luminance() > 0.5 else Color.WHITE
            draw_line(mid + Vector2(-8, 0), mid + Vector2(-2, 6), ink, 4.5, true)
            draw_line(mid + Vector2(-2, 6), mid + Vector2(9, -6), ink, 4.5, true)
        return
    var box := DUI.sb(DUI.card(), 20, 0.0)
    box.set_border_width_all(4 if chosen else 2)
    box.border_color = fg if chosen else Color(fg.r, fg.g, fg.b, 0.18)
    draw_style_box(box, r)
    var label_h := 30.0
    var area := Rect2(r.position + Vector2(10, 10), Vector2(r.size.x - 20, r.size.y - label_h - 14))
    if preview == "tap" or preview == "long":
        var pal := _palette(Settings.skin)
        draw_style_box(DUI.sb(pal["bg"], 12, 0.0), area)
        var w := minf(area.size.x - 14.0, 58.0)
        var x := area.position.x + (area.size.x - w) * 0.5
        if preview == "tap":
            NoteArt.draw_tap(self, Rect2(x, area.position.y + (area.size.y - 44.0) * 0.5, w, 44.0), str(value), pal, NoteArt.NORMAL)
        else:
            NoteArt.draw_long(self, Rect2(x, area.position.y + 6.0, w, area.size.y - 12.0), 30.0, str(value), pal, NoteArt.NORMAL, 0.0, 30.0, Settings.tap_style)
    elif preview == "palette":
        var p := _palette(str(value))
        draw_style_box(DUI.sb(p["bg"], 14, 0.0), area)
        var cw := (area.size.x - 24.0) / 3.0
        var cols := [p["note"], p["long"], p["fx"]]
        for i in 3:
            draw_style_box(DUI.sb(cols[i], 8, 0.0), Rect2(area.position.x + 6.0 + i * (cw + 6.0), area.position.y + 12.0, cw, area.size.y - 24.0))
    elif preview == "theme":
        var dk: bool = str(value) == "dark"
        draw_style_box(DUI.sb(Color("151815") if dk else Color("b4d84a"), 12, 0.0), area)
        draw_style_box(DUI.sb(Color("262b22") if dk else Color("eaf9d6"), 8, 0.0), Rect2(area.position + Vector2(8, 10), Vector2(area.size.x - 16, 22)))
        draw_style_box(DUI.sb(Color("b4d84a") if dk else Color("151815"), 8, 0.0), Rect2(area.position + Vector2(8, 40), Vector2(area.size.x * 0.55, 18)))
    var f := DUI.font("xbold")
    var ty := r.end.y - 12.0 if preview != "" else r.position.y + r.size.y * 0.5 + 7.0
    draw_string(f, Vector2(r.position.x + 4.0, ty), title, HORIZONTAL_ALIGNMENT_CENTER, r.size.x - 8.0, 15 if preview != "" else 19, fg)
    if chosen:
        var c := Vector2(r.end.x - 15.0, r.position.y + 15.0)
        draw_circle(c, 12.0, fg)
        draw_line(c + Vector2(-6, 0), c + Vector2(-2, 4), DUI.LIME, 3.5, true)
        draw_line(c + Vector2(-2, 4), c + Vector2(6, -4), DUI.LIME, 3.5, true)
