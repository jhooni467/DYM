class_name WizardPanel
extends Control
## Create-new-level flow: name -> song -> BPM analysis -> sync -> editor.
## The imported song + settings are saved as a draft so nothing is lost if Android
## suspends or kills the app while the system file picker is open.
## Importing shows live progress (copy -> analyse -> decode) and can be cancelled at any step; a
## cancelled / failed import leaves no partial file behind.

var app
var level: Dictionary = {}
var song: Dictionary = {}
var name_edit: LineEdit
var status: Label
var sync: SyncPanel
var sync_box: Control
var create_btn: Button
var picker: FilePicker
var pick_btn: Button
var all_btn: Button
var prog_box: Control
var prog_lbl: Label
var prog: ProgressBar
var _ctl := {}
var _importing := false

func _ready() -> void:
    var bg := ColorRect.new()
    bg.color = DUI.bg()
    add_child(bg)
    bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var v := DUI.scroll_page(self, int(app.top_inset) + 16, int(app.bot_inset) + 30)
    v.add_child(DUI.header(I18n.t("wizard.title"), on_back))
    v.add_child(DUI.lbl(I18n.t("wizard.step_name"), 18))
    name_edit = LineEdit.new()
    name_edit.placeholder_text = I18n.t("wizard.name_ph")
    name_edit.max_length = 40
    name_edit.custom_minimum_size = Vector2(0, 56)
    name_edit.add_theme_font_override("font", DUI.font("bold"))
    name_edit.add_theme_font_size_override("font_size", 18)
    name_edit.add_theme_stylebox_override("normal", DUI.sb(DUI.card(), 20, 16.0))
    name_edit.add_theme_stylebox_override("focus", DUI.sb(DUI.card(), 20, 16.0))
    name_edit.add_theme_color_override("font_color", DUI.fg())
    name_edit.add_theme_color_override("font_placeholder_color", Color(DUI.fg().r, DUI.fg().g, DUI.fg().b, 0.55))
    name_edit.text_changed.connect(func(_t): _save_draft())
    v.add_child(name_edit)
    v.add_child(DUI.lbl(I18n.t("wizard.step_song"), 18))
    picker = FilePicker.new()
    add_child(picker)
    picker.picked.connect(_on_picked)
    picker.failed.connect(_show_error)
    pick_btn = DUI.btn(I18n.t("wizard.pick"), "lime", 60, 19)
    pick_btn.pressed.connect(DUI.debounced(func(): picker.pick(false)))
    v.add_child(pick_btn)
    all_btn = DUI.btn(I18n.t("wizard.pick_all"), "chip", 48, 16)
    all_btn.pressed.connect(DUI.debounced(func(): picker.pick(true)))
    v.add_child(all_btn)
    prog_box = DUI.panel(DUI.card(), 24, 14.0)
    prog_box.visible = false
    var pv := VBoxContainer.new()
    pv.add_theme_constant_override("separation", 8)
    prog_box.add_child(pv)
    prog_lbl = DUI.wrap(DUI.lbl("", 16))
    pv.add_child(prog_lbl)
    prog = ProgressBar.new()
    prog.show_percentage = false
    prog.custom_minimum_size = Vector2(0, 14)
    prog.max_value = 100.0
    pv.add_child(prog)
    var cancel := DUI.btn(I18n.t("wizard.cancel_import"), "chip", 48, 16)
    cancel.pressed.connect(func(): _ctl["cancel"] = true)
    pv.add_child(cancel)
    v.add_child(prog_box)
    status = DUI.wrap(DUI.lbl(I18n.t("wizard.hint"), 15))
    v.add_child(status)
    sync_box = DUI.panel(DUI.card(), 28, 18.0)
    sync_box.visible = false
    v.add_child(sync_box)
    sync = SyncPanel.new()
    sync_box.add_child(sync)
    sync.changed.connect(_save_draft)
    create_btn = DUI.btn(I18n.t("wizard.create"), "dark", 60, 18)
    DUI.set_enabled(create_btn, false)
    create_btn.pressed.connect(DUI.debounced(_create))
    v.add_child(create_btn)
    var d := Store.load_draft()
    if not d.is_empty():
        name_edit.text = str(d.get("name", ""))
        if await _use_song(d["song"], d):
            _set_status(I18n.t("wizard.restored") + " " + status.text, false)

func _process(_d: float) -> void:
    if not _importing:
        return
    var stage := str(_ctl.get("stage", "copy"))
    var p := float(_ctl.get("progress", -1.0))
    var txt := I18n.t("wizard.stage_" + stage)
    if p >= 0.0:
        txt += " %d%%" % int(p * 100.0)
        prog.value = p * 100.0
    else:
        prog.value = 0.0
    prog_lbl.text = txt

func _set_status(t: String, error: bool) -> void:
    status.text = t
    var c := Color("8a1c1c") if error else DUI.fg()
    status.add_theme_color_override("font_color", c)

func _show_error(msg: String) -> void:
    _set_status(msg, true)
    app.toast(I18n.t("err.import_failed"))

func _busy(on: bool) -> void:
    _importing = on
    prog_box.visible = on
    DUI.set_enabled(pick_btn, not on)
    DUI.set_enabled(all_btn, not on)
    if on:
        FX.enter(prog_box)

func _on_picked(uri: String) -> void:
    if _importing:
        return
    _ctl = {"cancel": false, "stage": "copy", "progress": -1.0}
    _busy(true)
    _set_status(I18n.t("wizard.importing"), false)
    var r: Dictionary = await Store.import_song(uri, _ctl)
    if not is_instance_valid(self):
        return
    if r.get("cancelled", false) or not r["ok"]:
        _busy(false)
    if r.get("cancelled", false):
        _set_status(I18n.t("wizard.cancelled"), false)
        return
    if not r["ok"]:
        _show_error(str(r["error"]))
        return
    var old := song
    var used: bool = await _use_song(r["song"], {})
    _busy(false)
    if used:
        if not old.is_empty() and old.get("file", "") != song["file"]:
            Store.discard_song(old)
        if r.get("duplicate", false):
            app.toast(I18n.t("wizard.duplicate"))
        sync.detect()
    else:
        Store.discard_song(r["song"])

func _info(sg: Dictionary) -> String:
    var parts: Array = [str(sg.get("codec", str(sg["ext"]).to_upper()))]
    var rate := int(sg.get("sample_rate", 0))
    if rate > 0:
        parts.append("%s kHz" % str(snappedf(float(rate) / 1000.0, 0.1)))
    var bits := int(sg.get("bits", 0))
    if bits > 0 and str(sg.get("codec", "")).begins_with("PCM") == false and str(sg.get("container", "")) == "FLAC":
        parts.append("%d-bit" % bits)
    parts.append(I18n.t("wizard.mono") if int(sg.get("channels", 2)) == 1 else I18n.t("wizard.stereo"))
    return " · ".join(parts)

func _use_song(sg: Dictionary, d: Dictionary) -> bool:
    if not await Music.load_song_async(sg):
        _show_error(Music.last_error)
        return false
    song = sg
    if name_edit.text.strip_edges() == "":
        name_edit.text = str(song["title"])
    level = Store.new_level(name_edit.text, song)
    level["bpm"] = float(d.get("bpm", 120.0))
    level["offset"] = float(d.get("offset", 0.0))
    for c in sync.get_children():
        c.queue_free()
    sync.setup(level)
    sync_box.visible = true
    FX.enter(sync_box)
    DUI.set_enabled(create_btn, true)
    var art := (" " + I18n.t("wizard.by") + " " + str(song["artist"])) if str(song["artist"]) != "" else ""
    _set_status("%s%s\n%s - %s" % [song["title"], art, _fmt(Music.duration()), _info(song)], false)
    _save_draft()
    return true

func _save_draft() -> void:
    if song.is_empty() or level.is_empty():
        return
    Store.save_draft({"song": song, "name": name_edit.text, "bpm": level["bpm"], "offset": level["offset"]})

func _fmt(s: float) -> String:
    return "%d:%02d" % [int(s) / 60, int(s) % 60]

func _create() -> void:
    level["name"] = name_edit.text.strip_edges() if name_edit.text.strip_edges() != "" else I18n.t("wizard.untitled")
    level["opened"] = Time.get_unix_time_from_system()
    if not Store.save_level(level):
        app.toast(I18n.t("err.save_level"))
        return
    Store.clear_draft()
    Music.stop()
    app.pop_overlay(self)
    app.open_editor(level)

func on_back() -> void:
    _ctl["cancel"] = true
    Music.stop()
    if not song.is_empty() and Store.get_level(str(level.get("id", ""))) == null:
        Store.discard_song(song)
    Store.clear_draft()
    app.pop_overlay(self)
