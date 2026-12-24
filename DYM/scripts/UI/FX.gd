class_name FX
extends RefCounted
## One animation system for the whole UI. Every function is a no-op (instant state change)
## when Settings.anim is off, so essential interactions never depend on animation.

static func on() -> bool:
    return Settings.anim

## Returns a fresh tween for a channel on a node, killing the previous one on that channel.
static func tw(n: Node, channel: String) -> Tween:
    var key := "fx_" + channel
    if n.has_meta(key):
        var old = n.get_meta(key)
        if old is Tween and old.is_valid():
            old.kill()
    var t := n.create_tween()
    n.set_meta(key, t)
    return t

static func press_color(base: Color) -> Color:
    if base.a < 0.1:
        return Color(1, 1, 1, 0.14)
    return base.darkened(0.14) if base.get_luminance() > 0.55 else base.lerp(Color.WHITE, 0.2)

## Press/release feedback: scale + colour. `sb` is the button's single shared StyleBoxFlat.
static func juice(b: BaseButton, sb: StyleBoxFlat) -> void:
    b.resized.connect(func(): b.pivot_offset = b.size / 2.0)
    b.button_down.connect(func():
        if b.disabled:
            return
        var base: Color = sb.get_meta("base", sb.bg_color)
        if not on():
            sb.bg_color = press_color(base)
            return
        var t := tw(b, "s")
        t.set_parallel(true)
        t.tween_property(b, "scale", Vector2(0.94, 0.94), 0.07).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
        t.tween_property(sb, "bg_color", press_color(base), 0.07))
    b.button_up.connect(func():
        var base: Color = sb.get_meta("base", sb.bg_color)
        if not on():
            sb.bg_color = base
            b.scale = Vector2.ONE
            return
        var t := tw(b, "s")
        t.set_parallel(true)
        t.tween_property(b, "scale", Vector2.ONE, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
        t.tween_property(sb, "bg_color", base, 0.16))

static func set_fg(b: Control, c: Color) -> void:
    for k in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
        b.add_theme_color_override(k, c)
    b.add_theme_color_override("font_disabled_color", Color(c.r, c.g, c.b, 0.4))
    if b.has_meta("icon"):   # icon buttons: the vector icon follows the text colour
        var ic = b.get_meta("icon")
        ic.col = c
        ic.queue_redraw()

## Animated switch between visual kinds (selected / unselected, etc.).
static func to_kind(b: Button, kind: String) -> void:
    var pal := DUI.palette(kind)
    var sb: StyleBoxFlat = b.get_meta("sb")
    var from_bg: Color = sb.bg_color
    var from_fg: Color = b.get_theme_color("font_color")
    var to_bg: Color = pal["bg"]
    var to_fg: Color = pal["fg"]
    sb.set_meta("base", to_bg)
    var d: StyleBoxFlat = b.get_meta("sb_dis")
    d.bg_color = Color(to_bg.r, to_bg.g, to_bg.b, 0.35)
    if not on() or from_bg.is_equal_approx(to_bg):
        sb.bg_color = to_bg
        set_fg(b, to_fg)
        return
    var step := func(x: float):
        sb.bg_color = from_bg.lerp(to_bg, x)
        set_fg(b, from_fg.lerp(to_fg, x))
    tw(b, "k").tween_method(step, 0.0, 1.0, 0.2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
    if kind == "chip_on":
        pop(b)

## Small attention pop (selection changed).
static func pop(n: Control) -> void:
    if not on():
        return
    var t := tw(n, "pop")
    t.tween_property(n, "scale", Vector2(1.08, 1.08), 0.08).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
    t.tween_property(n, "scale", Vector2.ONE, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

## Fade + slide a control in (lists, cards). `delay` staggers siblings, `dy` is the start offset.
## Layout-safe: the node's real position is never lost.
## - Container child: tweens `position.y` around the position the container assigned (read after
##   the first layout pass, and refreshed whenever the container re-sorts), ending exactly there.
## - Other controls: tweens offset_top/offset_bottom by the same amount, so anchors still win.
static func enter(n: Control, delay: float = 0.0, dy: float = 14.0) -> void:
    if not on() or not n.is_inside_tree():
        return
    n.modulate.a = 0.0
    var container: Container = n.get_parent() as Container
    var in_container := container != null
    var st := {"base": 0.0, "ot": n.offset_top, "ob": n.offset_bottom}
    var place := func(off: float):
        if not is_instance_valid(n):
            return
        if in_container:
            n.position.y = float(st["base"]) + off
        else:
            n.offset_top = float(st["ot"]) + off
            n.offset_bottom = float(st["ob"]) + off
    var on_sort := func():
        if is_instance_valid(n):
            st["base"] = n.position.y
    if in_container:
        await n.get_tree().process_frame
        if not is_instance_valid(n):
            return
        st["base"] = n.position.y
        container.sort_children.connect(on_sort)
    var step := func(x: float):
        var e := 1.0 - pow(1.0 - x, 3.0)
        n.modulate.a = e
        place.call(dy * (1.0 - e))
    var done := func():
        if in_container and is_instance_valid(container) and container.sort_children.is_connected(on_sort):
            container.sort_children.disconnect(on_sort)
        if is_instance_valid(n):
            n.modulate.a = 1.0
            place.call(0.0)
    place.call(dy)
    var t := tw(n, "enter")
    t.tween_interval(delay)
    t.tween_method(step, 0.0, 1.0, 0.26)
    t.tween_callback(done)
