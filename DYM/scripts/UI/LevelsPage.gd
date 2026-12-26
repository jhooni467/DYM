class_name LevelsPage
extends Control

var app
var tab := "recent"
var v: VBoxContainer

func _ready() -> void:
    v = DUI.scroll_page(self)
    _build()

func _set_tab(t: String) -> void:
    tab = t
    _build()

func _list() -> Array:
    var a: Array = Store.levels.duplicate()
    if tab == "recent":
        a = a.filter(func(l): return float(l["opened"]) > 0.0 or float(l["edited"]) > float(l["created"]) + 1.0)
        a.sort_custom(func(x, y): return maxf(float(x["opened"]), float(x["edited"])) > maxf(float(y["opened"]), float(y["edited"])))
        return a.slice(0, 20)
    if tab == "favs":
        a = a.filter(func(l): return bool(l["fav"]))
    a.sort_custom(func(x, y): return float(x["created"]) > float(y["created"]))
    return a

func _build() -> void:
    for c in v.get_children():
        c.queue_free()
    v.add_child(DUI.lbl(I18n.t("levels.title"), 34))
    var tabs := HBoxContainer.new()
    tabs.add_theme_constant_override("separation", 8)
    for it in [["recent", I18n.t("levels.recent")], ["created", I18n.t("levels.created")], ["favs", I18n.t("levels.favs")]]:
        var b := DUI.btn(it[1], "chip_on" if tab == it[0] else "chip", 50, 16)
        b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        b.pressed.connect(_set_tab.bind(it[0]))
        tabs.add_child(b)
    v.add_child(tabs)
    var items := _list()
    if items.is_empty():
        _empty()
        return
    var i := 0
    for l in items:
        var c := _card(l)
        v.add_child(c)
        FX.enter(c, minf(i * 0.05, 0.3))
        i += 1

func _empty() -> void:
    var e := VBoxContainer.new()
    e.add_theme_constant_override("separation", 10)
    e.custom_minimum_size = Vector2(0, 360)
    e.alignment = BoxContainer.ALIGNMENT_CENTER
    var f := SadFace.new()
    f.custom_minimum_size = Vector2(120, 120)
    f.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
    e.add_child(f)
    var t := DUI.wrap(DUI.lbl(I18n.t("levels.empty_" + tab + "_t"), 22))
    t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    e.add_child(t)
    var d := DUI.wrap(DUI.dim(I18n.t("levels.empty_" + tab)))
    d.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    e.add_child(d)
    v.add_child(e)

func _pill(text: String) -> Control:
    var p := DUI.panel(Color(1, 1, 1, 0.12), 14, 0.0)
    p.add_theme_stylebox_override("panel", DUI.sb(Color(1, 1, 1, 0.12), 14, 6.0))
    p.add_child(DUI.lbl(text, 14, DUI.PAPER, "bold"))
    return p

func _card(l: Dictionary) -> Control:
    var card := DUI.panel(DUI.dk(), 28, 14.0)
    var h := HBoxContainer.new()
    h.add_theme_constant_override("separation", 12)
    card.add_child(h)
    var play := DUI.icon_btn("play", 68, DUI.LIME, DUI.INK)
    play.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    play.pressed.connect(DUI.debounced(func(): app.play_level(l), 600))
    h.add_child(play)
    var col := VBoxContainer.new()
    col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    col.add_theme_constant_override("separation", 4)
    h.add_child(col)
    var n := DUI.lbl(str(l["name"]), 21, DUI.PAPER)
    n.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    n.clip_text = true
    col.add_child(n)
    var s := DUI.lbl(str(l["song"]["title"]), 14, Color(DUI.PAPER.r, DUI.PAPER.g, DUI.PAPER.b, 0.78))
    s.clip_text = true
    s.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    col.add_child(s)
    var meta := HFlowContainer.new()
    meta.add_theme_constant_override("h_separation", 5)
    meta.add_theme_constant_override("v_separation", 5)
    col.add_child(meta)
    var d := int(l["diff"])
    meta.add_child(_pill(I18n.t("levels.bpm", [str(snappedf(float(l["bpm"]), 0.1))])))
    meta.add_child(_pill(I18n.t("diff." + str(d))))
    meta.add_child(_pill(I18n.t("levels.notes", [l["notes"].size()])))
    if l["best"] != null:
        meta.add_child(_pill(I18n.t("levels.best", [int(l["best"]["score"])])))
    var pips := Pips.new()
    pips.value = d
    col.add_child(pips)
    var acts := HBoxContainer.new()
    acts.add_theme_constant_override("separation", 8)
    col.add_child(acts)
    var fav := DUI.icon_btn("heart", 44, Color(1, 1, 1, 0.12), DUI.LIME)
    fav.get_meta("icon").filled = bool(l["fav"])
    fav.pressed.connect(func():
        l["fav"] = not bool(l["fav"])
        Store.save_level(l, false)
        _build())
    acts.add_child(fav)
    var ed := DUI.icon_btn("pencil", 44, Color(1, 1, 1, 0.12), DUI.LIME)
    ed.pressed.connect(DUI.debounced(func(): app.open_editor(l), 600))
    acts.add_child(ed)
    var inf := DUI.icon_btn("dots", 44, Color(1, 1, 1, 0.12), DUI.LIME)
    inf.pressed.connect(DUI.debounced(func(): _info(l)))
    acts.add_child(inf)
    return card

func _info(l: Dictionary) -> void:
    var c := VBoxContainer.new()
    c.add_theme_constant_override("separation", 8)
    c.add_child(DUI.lbl(str(l["name"]), 24))
    var sg: Dictionary = l["song"]
    var codec := str(sg.get("codec", str(sg["ext"]).to_upper()))
    var rate := int(sg.get("sample_rate", 0))
    var fmt_line := codec
    if rate > 0:
        fmt_line += " · %s kHz" % str(snappedf(float(rate) / 1000.0, 0.1))
    fmt_line += " · " + (I18n.t("wizard.mono") if int(sg.get("channels", 2)) == 1 else I18n.t("wizard.stereo"))
    var dur := int(float(sg["duration"]))
    var lines := [I18n.t("info.song", [sg["title"]]),
        I18n.t("info.artist", [sg["artist"] if str(sg["artist"]) != "" else I18n.t("info.unknown")]),
        I18n.t("info.file", [sg["orig_name"], "%d:%02d" % [dur / 60, dur % 60]]),
        I18n.t("info.format", [fmt_line]),
        I18n.t("info.bpm", [str(snappedf(float(l["bpm"]), 0.1)), int(float(l["offset"]))]),
        I18n.t("info.notes", [l["notes"].size(), I18n.t("diff." + str(int(l["diff"])))]),
        I18n.t("info.created", [Time.get_datetime_string_from_unix_time(int(l["created"])).replace("T", " ")])]
    if l["best"] != null:
        lines.append(I18n.t("info.best", [int(l["best"]["score"]), int(float(l["best"]["acc"]) * 100.0)]))
    for t in lines:
        c.add_child(DUI.wrap(DUI.lbl(t, 15)))
    c.add_child(DUI.lbl(I18n.t("info.skin"), 15))
    var skins := ["default"] + DUI.SKINS.keys()
    var skin_l := {"default": I18n.t("info.skin_default")}
    for k in DUI.SKINS.keys():
        skin_l[k] = I18n.t("skin.palette_" + str(k))
    var cur: String = str(l["skin"]) if str(l["skin"]) != "" else "default"
    c.add_child(DUI.options(skins, cur, skin_l, "palette", 2, func(o):
        l["skin"] = "" if o == "default" else o
        l["colors"] = {} if o == "default" else LevelColors.PRESETS[o].duplicate()
        Store.save_level(l, false)))
    var row := HBoxContainer.new()
    row.add_theme_constant_override("separation", 8)
    var close := DUI.btn(I18n.t("common.close"), "dark", 56)
    close.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    var del := DUI.btn(I18n.t("common.delete"), "chip", 56)
    del.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    row.add_child(del)
    row.add_child(close)
    c.add_child(row)
    var layer := DUI.modal(app, c)
    close.pressed.connect(DUI.close.bind(layer))
    del.pressed.connect(func():
        DUI.close(layer)
        _confirm_delete(l))

func _confirm_delete(l: Dictionary) -> void:
    var c := VBoxContainer.new()
    c.add_theme_constant_override("separation", 12)
    c.add_child(DUI.wrap(DUI.lbl(I18n.t("levels.delete_title"), 24)))
    c.add_child(DUI.wrap(DUI.lbl(I18n.t("levels.delete_text", [l["name"]]), 15)))
    var row := HBoxContainer.new()
    row.add_theme_constant_override("separation", 8)
    var no := DUI.btn(I18n.t("common.cancel"), "chip", 56)
    no.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    var yes := DUI.btn(I18n.t("common.delete"), "dark", 56)
    yes.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    row.add_child(no)
    row.add_child(yes)
    c.add_child(row)
    var layer := DUI.modal(app, c)
    no.pressed.connect(DUI.close.bind(layer))
    yes.pressed.connect(DUI.debounced(func():
        Store.delete_level(str(l["id"]))
        DUI.close(layer)
        _build()))
