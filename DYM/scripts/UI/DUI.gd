class_name DUI
extends RefCounted
## DYM design language: flat lime / mint / near-black, rounded pills, no gradients.

const LIME := Color("b4d84a")
const LIME_D := Color("a6cf3a")
const MINT := Color("eaf9d6")
const INK := Color("151815")
const PAPER := Color("f2f8e6")
const NONE := Color(0, 0, 0, 0)

const SKINS := {
    "classic": {"bg": Color("eaf9d6"), "lane": Color("cfe597"), "note": Color("151815"), "long": Color("2b3a12"), "line": Color("a6cf3a"), "fx": Color("b4d84a")},
    "midnight": {"bg": Color("0f120e"), "lane": Color("2a3326"), "note": Color("b4d84a"), "long": Color("7fb02a"), "line": Color("f2f8e6"), "fx": Color("b4d84a")},
    "mono": {"bg": Color("ffffff"), "lane": Color("dddddd"), "note": Color("111111"), "long": Color("444444"), "line": Color("111111"), "fx": Color("999999")},
}

static func dark() -> bool:
    return Settings.ui_theme == "dark"
static func bg() -> Color:
    return Color("0f120e") if dark() else LIME
static func card() -> Color:
    return Color("1b2119") if dark() else MINT
static func fg() -> Color:
    return PAPER if dark() else INK
static func dk() -> Color:
    return Color("050605") if dark() else INK

static func sb(col: Color, radius: int = 24, m: float = 14.0) -> StyleBoxFlat:
    var s := StyleBoxFlat.new()
    s.bg_color = col
    s.set_corner_radius_all(radius)
    s.set_content_margin_all(m)
    s.anti_aliasing = true
    return s

static var _fonts := {}

## Inter (SIL OFL 1.1), bundled in assets/fonts: "reg" 400, "bold" 700, "xbold" 800.
static func font(w: String) -> Font:
    if _fonts.has(w):
        return _fonts[w]
    var path := "res://assets/fonts/Inter-Regular.otf"
    if w == "bold":
        path = "res://assets/fonts/Inter-Bold.otf"
    elif w == "xbold":
        path = "res://assets/fonts/Inter-ExtraBold.otf"
    var f: Font = load(path)
    if f == null:
        f = ThemeDB.fallback_font
    _fonts[w] = f
    return f

static func palette(kind: String) -> Dictionary:
    match kind:
        "lime":
            return {"bg": LIME, "fg": INK}
        "chip":
            return {"bg": Color(1, 1, 1, 0.10) if dark() else Color(0.35, 0.45, 0.1, 0.16), "fg": fg()}
        "chip_on":
            return {"bg": LIME if dark() else INK, "fg": INK if dark() else PAPER}
    return {"bg": dk(), "fg": PAPER}

## Single entry point for button looks. First call builds the styleboxes and hooks the
## press animation (FX.juice); later calls animate to the new kind.
static func style_btn(b: Button, kind: String, radius: int = 24) -> void:
    if b.has_meta("sb"):
        FX.to_kind(b, kind)
        return
    var pal := palette(kind)
    var bg_c: Color = pal["bg"]
    var s := sb(bg_c, radius, 12.0)
    s.set_meta("base", bg_c)
    for st in ["normal", "hover", "pressed", "focus"]:
        b.add_theme_stylebox_override(st, s)
    var d := sb(Color(bg_c.r, bg_c.g, bg_c.b, 0.35), radius, 12.0)
    b.add_theme_stylebox_override("disabled", d)
    b.set_meta("sb", s)
    b.set_meta("sb_dis", d)
    FX.set_fg(b, pal["fg"])
    FX.juice(b, s)

static func btn(text: String, kind: String = "dark", h: int = 56, fs: int = 18) -> Button:
    var b := Button.new()
    b.text = text
    b.custom_minimum_size = Vector2(0, h)
    b.focus_mode = Control.FOCUS_NONE
    b.add_theme_font_override("font", font("bold"))
    b.add_theme_font_size_override("font_size", fs)
    style_btn(b, kind, h / 2 if h <= 56 else 24)
    return b

## Rounded-square toggle with a vector icon (editor toolbar). `tip` is the desktop tooltip; touch
## users get the same text through DUI.long_press (hint line) and the first-use guide.
static func tool_btn(kind: String, tip: String, sz: int = 52, selected: bool = false) -> Button:
    var b := Button.new()
    b.custom_minimum_size = Vector2(sz, sz)
    b.focus_mode = Control.FOCUS_NONE
    b.tooltip_text = tip
    var ic := DIcon.new()
    ic.kind = kind
    ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
    b.add_child(ic)
    ic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, int(sz * 0.2))
    b.set_meta("icon", ic)
    style_btn(b, "chip_on" if selected else "chip", 16)
    return b

static func set_enabled(b: Button, on: bool) -> void:
    b.disabled = not on
    if b.has_meta("icon"):
        b.get_meta("icon").modulate.a = 1.0 if on else 0.35

## Wraps a no-argument callback so a double tap / double click only runs it once per `ms`.
static func debounced(cb: Callable, ms: int = 350) -> Callable:
    var st := {"t": -1000000}
    return func():
        var now := Time.get_ticks_msec()
        if now - int(st["t"]) < ms:
            return
        st["t"] = now
        cb.call()

## Calls cb when the button is held for `ms` (used to show a tool's description on touch screens).
static func long_press(b: BaseButton, cb: Callable, ms: int = 450) -> void:
    b.button_down.connect(func():
        var tm := b.get_tree().create_timer(float(ms) / 1000.0)
        b.set_meta("lp", tm)
        tm.timeout.connect(func():
            if is_instance_valid(b) and b.button_pressed and b.get_meta("lp", null) == tm:
                cb.call()))

## Shared page header: back button + title with fixed spacing so they can never crowd each other.
static func header(title: String, back: Callable) -> HBoxContainer:
    var row := HBoxContainer.new()
    row.add_theme_constant_override("separation", 16)
    row.custom_minimum_size = Vector2(0, 52)
    var bb := icon_btn("back", 48)
    bb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    bb.pressed.connect(debounced(back))
    row.add_child(bb)
    var l := lbl(title, 28)
    l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    l.size_flags_vertical = Control.SIZE_FILL
    l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    l.clip_text = true
    l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    row.add_child(l)
    return row

## Secondary text with enough contrast on both the lime background and the dark cards.
static func dim(text: String, size: int = 14) -> Label:
    var c := fg()
    return lbl(text, size, Color(c.r, c.g, c.b, 0.82))

static func icon_btn(kind: String, sz: int = 48, bgc: Color = NONE, fgc: Color = LIME) -> Button:
    if bgc.a == 0.0:
        bgc = dk()
    var b := Button.new()
    b.custom_minimum_size = Vector2(sz, sz)
    b.focus_mode = Control.FOCUS_NONE
    var s := sb(bgc, sz / 2, 0.0)
    s.set_meta("base", bgc)
    for st in ["normal", "hover", "pressed", "focus"]:
        b.add_theme_stylebox_override(st, s)
    b.add_theme_stylebox_override("disabled", sb(Color(bgc.r, bgc.g, bgc.b, 0.35), sz / 2, 0.0))
    var ic := DIcon.new()
    ic.kind = kind
    ic.col = fgc
    ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
    b.add_child(ic)
    ic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    b.set_meta("icon", ic)
    FX.juice(b, s)
    return b

static func lbl(text: String, size: int = 18, col: Color = NONE, weight: String = "") -> Label:
    size = maxi(size, 14)
    var l := Label.new()
    l.text = text
    var w := weight if weight != "" else ("xbold" if size >= 24 else ("bold" if size >= 18 else "reg"))
    l.add_theme_font_override("font", font(w))
    l.add_theme_font_size_override("font_size", size)
    l.add_theme_color_override("font_color", col if col.a > 0.0 else fg())
    return l

static func wrap(l: Label) -> Label:
    l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    return l

static func panel(col: Color, radius: int = 28, m: float = 16.0) -> PanelContainer:
    var p := PanelContainer.new()
    p.add_theme_stylebox_override("panel", sb(col, radius, m))
    return p

static func scroll_page(parent: Control, top: int = 70, bottom: int = 130) -> VBoxContainer:
    var sc := SwipeScroll.new()
    sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
    parent.add_child(sc)
    sc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var m := MarginContainer.new()
    m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    # phones: 20 px side margins; tablets / very wide screens: content is capped at ~560 px and centred
    var side := 20
    if parent.is_inside_tree():
        side = maxi(20, int((parent.get_viewport_rect().size.x - 560.0) / 2.0))
    m.add_theme_constant_override("margin_left", side)
    m.add_theme_constant_override("margin_right", side)
    m.add_theme_constant_override("margin_top", top)
    m.add_theme_constant_override("margin_bottom", bottom)
    sc.add_child(m)
    var v := VBoxContainer.new()
    v.add_theme_constant_override("separation", 14)
    m.add_child(v)
    return v

## Centred dialog. Content taller than the screen scrolls instead of being cut off.
static func modal(host: Control, content: Control) -> Control:
    var dim := ColorRect.new()
    dim.color = Color(0, 0, 0, 0.55)
    host.add_child(dim)
    dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var cc := CenterContainer.new()
    dim.add_child(cc)
    cc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var p := panel(bg(), 28, 18.0)
    var view := host.get_viewport_rect().size
    p.custom_minimum_size = Vector2(minf(view.x - 28.0, 440.0), 0)
    cc.add_child(p)
    var sc := SwipeScroll.new()
    sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
    p.add_child(sc)
    content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    sc.add_child(content)
    var fit := func():
        if is_instance_valid(sc) and is_instance_valid(content):
            sc.custom_minimum_size.y = minf(content.get_combined_minimum_size().y, view.y - 130.0)
    content.minimum_size_changed.connect(fit)
    content.resized.connect(fit)
    fit.call_deferred()
    if FX.on():
        dim.modulate.a = 0.0
        p.scale = Vector2(0.92, 0.92)
        p.resized.connect(func(): p.pivot_offset = p.size / 2.0)
        var t := dim.create_tween().set_parallel(true)
        t.tween_property(dim, "modulate:a", 1.0, 0.16)
        t.tween_property(p, "scale", Vector2.ONE, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
    return dim

## Animated close (instant when animations are off). Input to the layer stops immediately.
static func close(layer: Control) -> void:
    if layer == null or not is_instance_valid(layer) or layer.has_meta("closing"):
        return
    layer.set_meta("closing", true)
    layer.process_mode = Node.PROCESS_MODE_DISABLED
    layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
    if not FX.on():
        layer.queue_free()
        return
    var t := layer.get_parent().create_tween()
    t.tween_property(layer, "modulate:a", 0.0, 0.12)
    t.tween_callback(layer.queue_free)

## A grid of selectable cards (language, theme, palette, note designs). `preview` picks what each
## card draws; cb(value) runs when a different card is chosen.
static func options(values: Array, current, labels: Dictionary, preview: String, columns: int, cb: Callable) -> GridContainer:
    var g := GridContainer.new()
    g.columns = columns
    g.add_theme_constant_override("h_separation", 10)
    g.add_theme_constant_override("v_separation", 10)
    var cards: Array = []
    for o in values:
        var c := OptionCard.new()
        c.value = o
        c.title = str(labels.get(o, o))
        c.preview = preview
        c.chosen = o == current
        cards.append(c)
        g.add_child(c)
        c.pressed.connect(func():
            for other in cards:
                other.chosen = other == c
                other.queue_redraw()
            cb.call(o))
    return g

## "Label ............ [switch]" row for on/off settings.
static func switch_row(text: String, on: bool, cb: Callable) -> HBoxContainer:
    var row := HBoxContainer.new()
    row.add_theme_constant_override("separation", 12)
    var l := DUI.wrap(lbl(text, 16))
    l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    l.size_flags_vertical = Control.SIZE_FILL
    row.add_child(l)
    var sw := ToggleSwitch.new()
    sw.set_pressed_no_signal(on)
    sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    sw.toggled.connect(cb)
    row.add_child(sw)
    return row

static func slider(mn: float, mx: float, step: float, val: float, cb: Callable) -> TouchSlider:
    var s := TouchSlider.new()
    s.min_value = mn
    s.max_value = mx
    s.step = step
    s.value = val
    s.value_changed.connect(cb)
    return s
