extends Control
## DYM Core: navigation shell, floating nav bar, settings button, animated page + overlay stack.

const PAGES := ["creator", "levels", "online"]
var holder: Control
var page = null
var cur := ""
var bg: ColorRect
var nav: PanelContainer = null
var gear: Button = null
var brand: Label = null
var nav_btns := {}
var overlays: Array = []
var top_inset := 0.0
var bot_inset := 0.0
var _loading := false

func _ready() -> void:
    bg = ColorRect.new()
    add_child(bg)
    bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    holder = Control.new()
    holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
    add_child(holder)
    holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    _insets()
    _chrome()
    show_page("creator", false)
    Settings.changed.connect(_on_settings)
    var route_timer := Timer.new()      # notices headphones / speaker changes
    route_timer.wait_time = 3.0
    route_timer.autostart = true
    route_timer.timeout.connect(_check_route)
    add_child(route_timer)
    _check_route.call_deferred()
    get_tree().root.size_changed.connect(_on_resized)

## Safe area (notch, rounded corners, gesture bar) converted to viewport units.
func _insets() -> void:
    var sa := DisplayServer.get_display_safe_area()
    var ws := DisplayServer.window_get_size()
    var vs := get_viewport_rect().size
    var t := 0.0
    var b := 0.0
    if ws.y > 0 and sa.size.y > 0:
        var k := vs.y / float(ws.y)
        t = sa.position.y * k
        b = (ws.y - sa.end.y) * k
    top_inset = t
    bot_inset = b
    holder.offset_top = top_inset
    holder.offset_bottom = -bot_inset

func _on_resized() -> void:
    var t := top_inset
    var b := bot_inset
    _insets()
    if not is_equal_approx(t, top_inset) or not is_equal_approx(b, bot_inset):
        _chrome()

func _on_settings(key: String) -> void:
    if key in Settings.VISUAL:
        _chrome()
        show_page(cur, false)

func _chrome() -> void:
    bg.color = DUI.bg()
    for n in [nav, gear, brand]:
        if n != null:
            n.queue_free()
    brand = DUI.lbl("DYM", 28, DUI.NONE, "xbold")
    brand.position = Vector2(22, top_inset + 14)
    add_child(brand)
    gear = DUI.icon_btn("gear", 50)
    gear.anchor_left = 1.0
    gear.anchor_right = 1.0
    gear.offset_left = -70
    gear.offset_right = -20
    gear.offset_top = top_inset + 10
    gear.offset_bottom = top_inset + 60
    gear.pressed.connect(open_settings)
    add_child(gear)
    var vw := get_viewport_rect().size.x
    var nw := minf(vw - 32.0, 380.0)
    nav = DUI.panel(DUI.dk(), 38, 6.0)
    nav.anchor_left = 0.5
    nav.anchor_right = 0.5
    nav.anchor_top = 1.0
    nav.anchor_bottom = 1.0
    nav.offset_left = -nw / 2.0
    nav.offset_right = nw / 2.0
    nav.offset_bottom = -(bot_inset + 14)
    nav.offset_top = -(bot_inset + 14 + 76)
    add_child(nav)
    var h := HBoxContainer.new()
    h.add_theme_constant_override("separation", 4)
    nav.add_child(h)
    nav_btns.clear()
    for it in [["creator", I18n.t("nav.creator"), "plus"], ["levels", I18n.t("nav.levels"), "list"], ["online", I18n.t("nav.online"), "globe"]]:
        var b := Button.new()
        b.custom_minimum_size = Vector2(0, 64)
        b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        b.focus_mode = Control.FOCUS_NONE
        var s := DUI.sb(Color(DUI.LIME.r, DUI.LIME.g, DUI.LIME.b, 0.0), 32, 0.0)
        s.set_meta("base", s.bg_color)
        for st in ["normal", "hover", "pressed", "focus", "disabled"]:
            b.add_theme_stylebox_override(st, s)
        var v := VBoxContainer.new()
        v.alignment = BoxContainer.ALIGNMENT_CENTER
        v.mouse_filter = Control.MOUSE_FILTER_IGNORE
        v.add_theme_constant_override("separation", 0)
        b.add_child(v)
        v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
        var ic := DIcon.new()
        ic.kind = it[2]
        ic.custom_minimum_size = Vector2(28, 28)
        ic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
        ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
        ic.resized.connect(func(): ic.pivot_offset = ic.size / 2.0)
        v.add_child(ic)
        var l := DUI.lbl(it[1], 14, DUI.NONE, "bold")
        l.clip_text = true
        l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
        l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        l.mouse_filter = Control.MOUSE_FILTER_IGNORE
        v.add_child(l)
        FX.juice(b, s)
        b.pressed.connect(_on_nav.bind(it[0]))
        h.add_child(b)
        nav_btns[it[0]] = {"b": b, "sb": s, "ic": ic, "l": l}
    _update_nav(false)
    _order_chrome()

## Root cause of the Settings overlap: _chrome() runs again whenever a visual setting (theme, skin,
## animations, language) or the safe area changes, and add_child() appended the brand, gear and nav
## bar as the LAST children - i.e. ABOVE any open overlay such as Settings, covering its header
## and bottom. The chrome now always sits directly above the page holder and below every overlay.
func _order_chrome() -> void:
    var idx := holder.get_index() + 1
    for n in [brand, gear, nav]:
        move_child(n, idx)
        idx += 1

func _on_nav(p: String) -> void:
    if p != cur:
        show_page(p)

func _update_nav(animate: bool = true) -> void:
    for k in nav_btns:
        var e: Dictionary = nav_btns[k]
        var on: bool = (k == cur)
        var s: StyleBoxFlat = e["sb"]
        var to_bg := Color(DUI.LIME.r, DUI.LIME.g, DUI.LIME.b, 1.0 if on else 0.0)
        var to_fg: Color = DUI.INK if on else Color("97a08a")
        var ic: DIcon = e["ic"]
        var l: Label = e["l"]
        s.set_meta("base", to_bg)
        if not animate or not FX.on():
            s.bg_color = to_bg
            ic.col = to_fg
            ic.queue_redraw()
            l.add_theme_color_override("font_color", to_fg)
            continue
        var from_bg := s.bg_color
        var from_fg := l.get_theme_color("font_color")
        var step := func(x: float):
            s.bg_color = from_bg.lerp(to_bg, x)
            var c := from_fg.lerp(to_fg, x)
            ic.col = c
            ic.queue_redraw()
            l.add_theme_color_override("font_color", c)
        FX.tw(e["b"], "nav").tween_method(step, 0.0, 1.0, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
        if on:
            FX.pop(ic)

## Pages cross-slide: the new page enters from the side of travel while the old one leaves.
## The old page is disabled immediately so it never blocks or steals input.
func show_page(pname: String, animate: bool = true) -> void:
    var old = page
    var dir := 1
    if PAGES.find(pname) < PAGES.find(cur):
        dir = -1
    var go: bool = animate and Settings.anim and old != null
    cur = pname
    match pname:
        "creator": page = CreatorPage.new()
        "levels": page = LevelsPage.new()
        _: page = OnlinePage.new()
    page.app = self
    page.mouse_filter = Control.MOUSE_FILTER_PASS
    holder.add_child(page)
    page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    _update_nav(animate)
    if old != null:
        if go:
            old.process_mode = Node.PROCESS_MODE_DISABLED
            var t := create_tween().set_parallel(true)
            t.tween_property(old, "modulate:a", 0.0, 0.16)
            t.tween_property(old, "position:x", -36.0 * dir, 0.2).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
            t.chain().tween_callback(old.queue_free)
        else:
            old.queue_free()
    if go:
        page.modulate.a = 0.0
        page.position.x = 36.0 * dir
        var t2 := create_tween().set_parallel(true)
        t2.tween_property(page, "modulate:a", 1.0, 0.24)
        t2.tween_property(page, "position:x", 0.0, 0.3).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

func refresh() -> void:
    show_page(cur, false)

## Overlays (editor, game, settings, wizard) rise in and sink out; navigation stays responsive.
func push_overlay(c: Control) -> void:
    add_child(c)
    c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    overlays.append(c)
    if Settings.anim:
        c.modulate.a = 0.0
        c.position.y = 48.0
        _animate_in(c)

## Starts the transition one frame later, so the time spent building the screen is not eaten out of
## the animation (that was visible as a jump).
func _animate_in(c: Control) -> void:
    await get_tree().process_frame
    if not is_instance_valid(c) or c.has_meta("closing"):
        return
    var t := create_tween().set_parallel(true)
    t.tween_property(c, "modulate:a", 1.0, 0.2)
    t.tween_property(c, "position:y", 0.0, 0.3).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

func _check_route() -> void:
    for o in overlays:          # never change the offset in the middle of a run
        if o is TilesGame or (o is TilesEditor and o._game != null):
            return
    var route := AudioRoute.current()
    var what := Settings.use_device(str(route["id"]))
    var label := I18n.t("route." + str(route["kind"]))
    if what == "applied":
        toast(I18n.t("latency.applied", [label, Settings.latency_ms]))
    elif what == "new":
        toast(I18n.t("latency.new_device", [label]))

## Loads a level's audio on a worker thread behind a small "loading" layer (no frozen screen).
func _load_level_audio(lv: Dictionary) -> bool:
    if _loading:
        return false
    _loading = true
    var shade := ColorRect.new()
    shade.color = Color(0, 0, 0, 0.45)
    add_child(shade)
    shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var l := DUI.lbl(I18n.t("common.loading"), 22, DUI.PAPER, "xbold")
    l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    shade.add_child(l)
    l.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    shade.modulate.a = 0.0      # only appears if loading takes noticeable time
    var t := shade.create_tween()
    t.tween_interval(0.12)
    t.tween_property(shade, "modulate:a", 1.0, 0.12)
    var ok: bool = await Music.load_song_async(lv["song"])
    shade.queue_free()
    _loading = false
    if not ok:
        toast(Music.last_error if Music.last_error != "" else I18n.t("err.level_audio"))
    return ok

func pop_overlay(c: Control) -> void:
    if not is_instance_valid(c) or c.has_meta("closing"):
        return
    c.set_meta("closing", true)
    overlays.erase(c)
    if not Settings.anim:
        c.queue_free()
        return
    c.process_mode = Node.PROCESS_MODE_DISABLED
    var t := create_tween().set_parallel(true)
    t.tween_property(c, "modulate:a", 0.0, 0.16)
    t.tween_property(c, "position:y", 40.0, 0.2).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
    t.chain().tween_callback(c.queue_free)

func open_settings() -> void:
    var p := SettingsPanel.new()
    p.app = self
    push_overlay(p)

func open_wizard() -> void:
    var w := WizardPanel.new()
    w.app = self
    push_overlay(w)

func open_editor(lv: Dictionary) -> void:
    if not await _load_level_audio(lv):
        return
    lv["opened"] = Time.get_unix_time_from_system()
    var e := TilesEditor.new()
    e.app = self
    e.level = lv
    push_overlay(e)

func play_level(lv: Dictionary) -> void:
    if not await _load_level_audio(lv):
        return
    lv["opened"] = Time.get_unix_time_from_system()
    Store.save_level(lv, false)
    var g := TilesGame.new()
    g.app = self
    push_overlay(g)
    g.start(lv, -2.0, true, func():
        pop_overlay(g)
        refresh())

func toast(text: String) -> void:
    var vw := get_viewport_rect().size.x
    var l := DUI.lbl(text, 16, DUI.PAPER, "bold")
    l.add_theme_stylebox_override("normal", DUI.sb(DUI.dk(), 22, 14.0))
    l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    l.anchor_left = 0.5
    l.anchor_right = 0.5
    l.anchor_top = 1.0
    l.anchor_bottom = 1.0
    l.offset_left = -(vw - 40.0) / 2.0
    l.offset_right = (vw - 40.0) / 2.0
    l.offset_top = -(bot_inset + 250)
    l.offset_bottom = -(bot_inset + 106)
    l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
    l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    l.mouse_filter = Control.MOUSE_FILTER_IGNORE
    add_child(l)
    FX.enter(l)
    var tw := create_tween()
    tw.tween_interval(3.5)
    tw.tween_property(l, "modulate:a", 0.0, 0.4)
    tw.tween_callback(l.queue_free)

func _notification(what: int) -> void:
    if what == NOTIFICATION_WM_GO_BACK_REQUEST:
        if _loading:
            return
        if overlays.size() > 0 and overlays.back().has_method("on_back"):
            overlays.back().on_back()
        elif cur != "creator":
            show_page("creator")
        else:
            get_tree().quit()
