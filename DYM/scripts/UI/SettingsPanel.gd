class_name SettingsPanel
extends Control

var app
var _root: Control
var _scroll: ScrollContainer = null

func _ready() -> void:
    Settings.changed.connect(_on_changed)
    _build()

func _on_changed(key: String) -> void:
    if key in Settings.VISUAL:
        _build()
    elif key == "latency_ms" or key == "latency_device":
        _update_latency()

## Note / palette cards draw with the current palette and tap design: repaint them after a change.
func _redraw_cards(v: VBoxContainer) -> void:
    for child in v.get_children():
        for card in child.get_children():
            card.queue_redraw()

## Rebuilds the whole panel (theme / language change) but keeps the scroll position.
func _build() -> void:
    var keep := 0
    if _scroll != null and is_instance_valid(_scroll):
        keep = _scroll.scroll_vertical
    if _root != null:
        _root.queue_free()
    _root = Control.new()
    add_child(_root)
    _root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var bg := ColorRect.new()
    bg.color = DUI.bg()
    _root.add_child(bg)
    bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var v := DUI.scroll_page(_root, int(app.top_inset) + 16, int(app.bot_inset) + 30)
    _scroll = v.get_parent().get_parent() as ScrollContainer
    v.add_child(DUI.header(I18n.t("settings.title"), on_back))
    _section(v, I18n.t("settings.language"))
    v.add_child(DUI.options(Settings.LANGS, Settings.lang, {"en": "English", "es": "Español"}, "", 2, func(o): Settings.update("lang", o)))

    _section(v, I18n.t("settings.appearance"))
    v.add_child(DUI.lbl(I18n.t("settings.theme"), 16))
    v.add_child(DUI.options(["light", "dark"], Settings.ui_theme, {"light": I18n.t("settings.theme_light"), "dark": I18n.t("settings.theme_dark")}, "theme", 2, func(o): Settings.update("ui_theme", o)))
    v.add_child(DUI.switch_row(I18n.t("settings.anim"), Settings.anim, func(on): Settings.update("anim", on)))
    v.add_child(DUI.switch_row(I18n.t("settings.level_fx"), Settings.level_fx, func(on): Settings.update("level_fx", on)))

    _section(v, I18n.t("settings.notes"))
    v.add_child(NotePreview.new())
    var skin_l := {}
    for k in DUI.SKINS.keys():
        skin_l[k] = I18n.t("skin.palette_" + str(k))
    v.add_child(DUI.lbl(I18n.t("settings.skin"), 16))
    v.add_child(DUI.options(DUI.SKINS.keys(), Settings.skin, skin_l, "palette", 3, func(o):
        Settings.update("skin", o)
        _redraw_cards(v)))
    var tap_l := {}
    for k in NoteArt.TAP_STYLES:
        tap_l[k] = I18n.t("skin.tap_" + str(k))
    v.add_child(DUI.lbl(I18n.t("settings.tap_design"), 16))
    v.add_child(DUI.options(NoteArt.TAP_STYLES, Settings.tap_style, tap_l, "tap", 3, func(o):
        Settings.update("tap_style", o)
        _redraw_cards(v)))
    var long_l := {}
    for k in NoteArt.LONG_STYLES:
        long_l[k] = I18n.t("skin.long_" + str(k))
    v.add_child(DUI.lbl(I18n.t("settings.long_design"), 16))
    v.add_child(DUI.options(NoteArt.LONG_STYLES, Settings.long_style, long_l, "long", 3, func(o): Settings.update("long_style", o)))
    v.add_child(DUI.wrap(DUI.dim(I18n.t("settings.designs_note"))))

    _section(v, I18n.t("settings.gameplay"))
    var sp := DUI.lbl(I18n.t("settings.speed", [Settings.speed]), 16)
    v.add_child(sp)
    v.add_child(DUI.slider(1, 10, 1, Settings.speed, func(x: float):
        Settings.update("speed", int(x))
        sp.text = I18n.t("settings.speed", [int(x)])))
    v.add_child(DUI.switch_row(I18n.t("settings.particles"), Settings.particles, func(on): Settings.update("particles", on)))
    v.add_child(DUI.switch_row(I18n.t("settings.pulse"), Settings.beat_pulse, func(on): Settings.update("beat_pulse", on)))
    v.add_child(DUI.switch_row(I18n.t("settings.can_fail"), Settings.can_fail, func(on): Settings.update("can_fail", on)))
    v.add_child(DUI.switch_row(I18n.t("settings.result_sound"), Settings.result_sound, func(on): Settings.update("result_sound", on)))

    _section(v, I18n.t("settings.audio"))
    v.add_child(DUI.lbl(I18n.t("settings.music_vol"), 16))
    v.add_child(DUI.slider(0.0, 1.0, 0.05, Settings.music_vol, func(x: float):
        Settings.update("music_vol", x)))
    v.add_child(DUI.switch_row(I18n.t("settings.hit_sounds"), Settings.hit_sound, func(on): Settings.update("hit_sound", on)))
    v.add_child(DUI.lbl(I18n.t("settings.hit_vol"), 16))
    v.add_child(DUI.slider(0.0, 1.0, 0.05, Settings.hit_vol, func(x: float):
        Settings.update("hit_vol", x)))
    _latency_section(v)
    v.add_child(DUI.lbl(I18n.t("settings.formats"), 16))
    v.add_child(DUI.wrap(DUI.dim(I18n.t("settings.formats_ok"))))
    v.add_child(DUI.wrap(DUI.dim(I18n.t("settings.formats_no"))))

    _section(v, I18n.t("settings.application"))
    var guide := DUI.btn(I18n.t("settings.show_guide"), "chip", 56, 17)
    guide.pressed.connect(func():
        Settings.update("guide_seen", false)
        app.toast(I18n.t("settings.guide_reset")))
    v.add_child(guide)
    v.add_child(DUI.wrap(DUI.dim(I18n.t("settings.about", [Version.NAME]))))
    var wipe := DUI.btn(I18n.t("settings.wipe"), "chip", 56, 17)
    wipe.pressed.connect(DUI.debounced(_confirm_wipe))
    v.add_child(wipe)
    if keep > 0:
        _restore_scroll.call_deferred(keep)

# ---- latency ------------------------------------------------------------------------------------
var _lat_info: Label = null
var _lat_slider: TouchSlider = null
var _lat_lbl: Label = null

func _latency_section(v: VBoxContainer) -> void:
    v.add_child(DUI.switch_row(I18n.t("latency.title"), Settings.latency_auto, func(on): Settings.update("latency_auto", on)))
    v.add_child(DUI.wrap(DUI.dim(I18n.t("latency.auto_desc"))))
    _lat_info = DUI.wrap(DUI.lbl("", 15))
    v.add_child(_lat_info)
    var mic := DUI.btn(I18n.t("latency.mic_btn"), "lime", 56, 17)
    mic.pressed.connect(DUI.debounced(_mic_calibrate))
    v.add_child(mic)
    var cal := DUI.btn(I18n.t("settings.calibrate"), "chip", 52, 16)
    cal.pressed.connect(DUI.debounced(_calibrate))
    v.add_child(cal)
    _lat_lbl = DUI.lbl("", 16)
    v.add_child(_lat_lbl)
    _lat_slider = DUI.slider(-200, 500, 5, Settings.latency_ms, func(x: float):
        if int(x) != Settings.latency_ms:
            Settings.set_latency(int(x)))
    v.add_child(_lat_slider)
    _update_latency()

func _update_latency() -> void:
    if _lat_info == null or not is_instance_valid(_lat_info):
        return
    var route := AudioRoute.current()
    var label := I18n.t("route." + str(route["kind"]))
    if str(route["name"]) != "":
        label += " (" + str(route["name"]) + ")"
    var reported := int(roundf(AudioServer.get_output_latency() * 1000.0))
    _lat_info.text = I18n.t("latency.info", [label, reported, Settings.latency_ms, reported + Settings.latency_ms])
    _lat_lbl.text = I18n.t("settings.latency", [Settings.latency_ms])
    if int(_lat_slider.value) != clampi(Settings.latency_ms, -200, 500):
        _lat_slider.set_value_no_signal(Settings.latency_ms)

func _mic_calibrate() -> void:
    var c := VBoxContainer.new()
    c.add_theme_constant_override("separation", 10)
    c.add_child(DUI.wrap(DUI.lbl(I18n.t("mic.title"), 22)))
    c.add_child(DUI.wrap(DUI.lbl(I18n.t("mic.text"), 15)))
    c.add_child(DUI.wrap(DUI.dim(I18n.t("mic.privacy"))))
    var res := DUI.wrap(DUI.lbl("", 15))
    c.add_child(res)
    var bar := ProgressBar.new()
    bar.show_percentage = false
    bar.max_value = 1.0
    bar.custom_minimum_size = Vector2(0, 14)
    c.add_child(bar)
    var go := DUI.btn(I18n.t("mic.start"), "lime", 56, 18)
    c.add_child(go)
    var close := DUI.btn(I18n.t("common.close"), "chip", 48, 16)
    c.add_child(close)
    var layer := DUI.modal(self, c)
    var cal := LatencyCalibrator.new()
    layer.add_child(cal)
    var st := {"busy": false}
    cal.status.connect(func(stage: String, f: float):
        res.text = I18n.t("mic." + stage)
        bar.value = f)
    cal.done.connect(func(r: Dictionary):
        st["busy"] = false
        DUI.set_enabled(go, true)
        bar.value = 0.0
        if r["ok"]:
            Settings.set_latency(int(r["correction_ms"]))
            res.text = I18n.t("mic.done", [int(roundf(float(r["round_trip_ms"]))), int(roundf(float(r["reported_ms"]))), int(r["input_ms"]), int(r["correction_ms"])])
        elif r["error"] != "cancelled":
            res.text = I18n.t("mic." + str(r["error"])))
    go.pressed.connect(func():
        if st["busy"]:
            return
        st["busy"] = true
        DUI.set_enabled(go, false)
        cal.run())
    close.pressed.connect(func():
        cal.cancelled = true
        DUI.close(layer))

func _restore_scroll(y: int) -> void:
    await get_tree().process_frame
    if _scroll != null and is_instance_valid(_scroll):
        _scroll.scroll_vertical = y

func _section(v: VBoxContainer, t: String) -> void:
    var l := DUI.lbl(t.to_upper(), 14, DUI.NONE, "bold")
    var c := DUI.fg()
    l.add_theme_color_override("font_color", Color(c.r, c.g, c.b, 0.8))
    v.add_child(l)

func _confirm_wipe() -> void:
    var c := VBoxContainer.new()
    c.add_theme_constant_override("separation", 12)
    c.add_child(DUI.wrap(DUI.lbl(I18n.t("settings.wipe_title"), 24)))
    c.add_child(DUI.wrap(DUI.lbl(I18n.t("settings.wipe_text"), 15)))
    var row := HBoxContainer.new()
    row.add_theme_constant_override("separation", 8)
    var no := DUI.btn(I18n.t("common.cancel"), "chip", 56)
    no.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    var yes := DUI.btn(I18n.t("common.delete"), "dark", 56)
    yes.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    row.add_child(no)
    row.add_child(yes)
    c.add_child(row)
    var layer := DUI.modal(self, c)
    no.pressed.connect(DUI.close.bind(layer))
    yes.pressed.connect(DUI.debounced(func():
        Store.delete_all()
        DUI.close(layer)
        app.refresh()))

func _calibrate() -> void:
    var c := VBoxContainer.new()
    c.add_theme_constant_override("separation", 12)
    c.add_child(DUI.wrap(DUI.lbl(I18n.t("calib.title"), 24)))
    c.add_child(DUI.wrap(DUI.lbl(I18n.t("calib.text"), 15)))
    var tap := DUI.btn(I18n.t("calib.tap"), "lime", 130, 32)
    c.add_child(tap)
    var res := DUI.wrap(DUI.lbl(I18n.t("calib.starting"), 15))
    c.add_child(res)
    var close := DUI.btn(I18n.t("common.cancel"), "chip", 48)
    c.add_child(close)
    var layer := DUI.modal(self, c)
    var st := {"n": 0, "last": 0, "diffs": []}
    var tm := Timer.new()
    tm.wait_time = 1.0
    layer.add_child(tm)
    tm.timeout.connect(func():
        if st["n"] >= 9:
            tm.stop()
            var d: Array = st["diffs"]
            if d.size() >= 4:
                d.sort()
                var med: float = d[d.size() / 2]
                # the song clock already subtracts the latency Android reports: store only the rest
                Settings.set_latency(clampi(int(round(med - AudioServer.get_output_latency() * 1000.0)), -200, 500))
                res.text = I18n.t("calib.done", [Settings.latency_ms])
            else:
                res.text = I18n.t("calib.not_enough")
            return
        st["n"] += 1
        st["last"] = Time.get_ticks_usec()
        Music.blip(1000.0))
    # touch-DOWN, not release: the release time is not when the player reacted to the beep
    tap.button_down.connect(func():
        if st["last"] == 0:
            return
        var diff := float(Time.get_ticks_usec() - int(st["last"])) / 1000.0
        if diff > 700.0:
            diff -= 1000.0
        st["diffs"].append(diff)
        res.text = I18n.t("calib.tap_n", [st["diffs"].size(), int(diff)]))
    close.pressed.connect(func():
        tm.stop()
        DUI.close(layer))
    tm.start()

func on_back() -> void:
    app.pop_overlay(self)
