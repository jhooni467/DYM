class_name TilesEditor
extends Control
## Tiles level editor: UI glue around TimelineView + SyncPanel + playtest.
## Toolbar = recognisable icons in three groups (tools / edit / view). Every control has a
## description: desktop tooltip, a hint line (shown when a tool is chosen or any icon is held), and a
## first-use guide. Buttons are disabled when their action cannot do anything (nothing to undo, no
## selection...).

const TOOLS := [["pan", "pan"], ["note", "tap"], ["long", "hold"], ["select", "select"]]
const SNAPS := [1, 2, 4, 8]

var app
var level: Dictionary = {}
var tl: TimelineView
var seek: TouchSlider
var time_lbl: Label
var play_btn: Button
var count_lbl: Label
var hint_lbl: Label
var tool_btns := {}
var snap_btn: Button
var met_btn: Button
var undo_btn: Button
var redo_btn: Button
var del_btn: Button
var dup_btn: Button
var all_btn: Button
var save_timer: Timer
var _upd := false
var _drag := false
var _drag_resume := false
var _game = null
var _icon_kind := "play"
var notes_box: VBoxContainer
var visual: VisualEditor = null
var mode_btns := {}
var hint_panel: PanelContainer
var _hint_id := 0

func _ready() -> void:
    var bg := ColorRect.new()
    bg.color = DUI.card()
    add_child(bg)
    bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var m := MarginContainer.new()
    add_child(m)
    m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    m.add_theme_constant_override("margin_top", int(app.top_inset) + 8)
    m.add_theme_constant_override("margin_bottom", int(app.bot_inset) + 8)
    m.add_theme_constant_override("margin_left", 12)
    m.add_theme_constant_override("margin_right", 12)
    var v := VBoxContainer.new()
    v.add_theme_constant_override("separation", 8)
    m.add_child(v)
    # header: back, title, help, save
    var top := HBoxContainer.new()
    top.add_theme_constant_override("separation", 10)
    var back := DUI.icon_btn("back", 48)
    back.pressed.connect(DUI.debounced(on_back))
    top.add_child(back)
    var title := DUI.lbl(str(level["name"]), 22)
    title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    title.clip_text = true
    title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    top.add_child(title)
    var help := DUI.tool_btn("help", I18n.t("editor.help"), 48)
    help.pressed.connect(DUI.debounced(_show_guide))
    top.add_child(help)
    var sv := DUI.tool_btn("save", I18n.t("editor.save"), 48)
    sv.pressed.connect(DUI.debounced(_save.bind(true)))
    top.add_child(sv)
    v.add_child(top)
    # mode switch (Notes | Visual) + Sync + Playtest in one row, to leave room for the timeline
    var modes := HBoxContainer.new()
    modes.add_theme_constant_override("separation", 6)
    for md in [["notes", "editor.mode_notes"], ["visual", "editor.mode_visual"]]:
        var mb := DUI.btn(I18n.t(md[1]), "chip_on" if md[0] == "notes" else "chip", 50, 17)
        mb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        mb.pressed.connect(_set_mode.bind(str(md[0])))
        mode_btns[md[0]] = mb
        modes.add_child(mb)
    var sync := DUI.tool_btn("clock", I18n.t("tip.sync"), 50)
    sync.pressed.connect(DUI.debounced(_open_sync))
    DUI.long_press(sync, func(): _hint(I18n.t("tip.sync")))
    modes.add_child(sync)
    var pt := DUI.tool_btn("play", I18n.t("tip.playtest"), 50)
    DUI.style_btn(pt, "lime", 16)
    pt.pressed.connect(DUI.debounced(_playtest, 700))
    DUI.long_press(pt, func(): _hint(I18n.t("tip.playtest")))
    modes.add_child(pt)
    v.add_child(modes)
    notes_box = VBoxContainer.new()
    notes_box.add_theme_constant_override("separation", 8)
    notes_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
    v.add_child(notes_box)
    # Toolbar groups. On narrow phones they wrap into several rows; keep that area independently
    # scrollable so it never pushes the note timeline off-screen or steals timeline gestures.
    var tool_scroll := SwipeScroll.new()
    tool_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    tool_scroll.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
    tool_scroll.custom_minimum_size.y = 64.0 if get_viewport_rect().size.x >= 760.0 else 116.0
    notes_box.add_child(tool_scroll)
    var bar := HFlowContainer.new()
    bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    bar.add_theme_constant_override("h_separation", 8)
    bar.add_theme_constant_override("v_separation", 8)
    tool_scroll.add_child(bar)
    var g1 := _group(bar)
    for it in TOOLS:
        var b := DUI.tool_btn(str(it[1]), I18n.t("tip." + str(it[0])), 52)
        b.pressed.connect(_set_tool.bind(str(it[0])))
        DUI.long_press(b, func(): _hint(I18n.t("tip." + str(it[0]))))
        tool_btns[str(it[0])] = b
        g1.add_child(b)
    var g4 := _group(bar)
    var zo := DUI.tool_btn("zoom_out", I18n.t("tip.zoom"), 46)
    zo.pressed.connect(func(): tl.zoom = maxf(40.0, tl.zoom * 0.8))
    DUI.long_press(zo, func(): _hint(I18n.t("tip.zoom")))
    g4.add_child(zo)
    var zi := DUI.tool_btn("zoom_in", I18n.t("tip.zoom"), 46)
    zi.pressed.connect(func(): tl.zoom = minf(320.0, tl.zoom * 1.25))
    DUI.long_press(zi, func(): _hint(I18n.t("tip.zoom")))
    g4.add_child(zi)
    met_btn = DUI.tool_btn("metro", I18n.t("tip.metro"), 46)
    met_btn.pressed.connect(_toggle_met)
    DUI.long_press(met_btn, func(): _hint(I18n.t("tip.metro")))
    g4.add_child(met_btn)
    var g2 := _group(bar)
    undo_btn = _edit_btn(g2, "undo", "tip.undo", func(): tl.undo())
    redo_btn = _edit_btn(g2, "redo", "tip.redo", func(): tl.redo())
    del_btn = _edit_btn(g2, "trash", "tip.delete", func(): tl.delete_selected())
    dup_btn = _edit_btn(g2, "copy", "tip.duplicate", func(): tl.duplicate_selected())
    all_btn = _edit_btn(g2, "all", "tip.all", func(): tl.select_all())
    var g3 := _group(bar)
    snap_btn = DUI.btn("1/16", "chip", 48, 16)
    snap_btn.custom_minimum_size = Vector2(72, 48)
    snap_btn.pressed.connect(_cycle_snap)
    DUI.long_press(snap_btn, func(): _hint(I18n.t("tip.snap")))
    g3.add_child(snap_btn)
    # timeline; the note count sits on it and hints appear over it only for a moment
    tl = TimelineView.new()
    tl.level = level
    tl.size_flags_vertical = Control.SIZE_EXPAND_FILL
    tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    tl.custom_minimum_size = Vector2(0, 240)
    tl.edited.connect(_on_edited)
    tl.state_changed.connect(_refresh)
    notes_box.add_child(tl)
    count_lbl = DUI.lbl("", 14)
    count_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
    tl.add_child(count_lbl)
    count_lbl.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 8)
    count_lbl.grow_horizontal = Control.GROW_DIRECTION_BEGIN
    hint_panel = DUI.panel(Color(DUI.INK.r, DUI.INK.g, DUI.INK.b, 0.92), 18, 10.0)
    hint_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
    hint_lbl = DUI.wrap(DUI.lbl("", 15, DUI.PAPER))
    hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    hint_panel.add_child(hint_lbl)
    tl.add_child(hint_panel)
    hint_panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE, Control.PRESET_MODE_MINSIZE, 10)
    hint_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
    hint_panel.visible = false
    # transport
    var trow := HBoxContainer.new()
    trow.add_theme_constant_override("separation", 10)
    play_btn = DUI.icon_btn("play", 56, DUI.LIME, DUI.INK)
    play_btn.pressed.connect(_toggle_play)
    trow.add_child(play_btn)
    time_lbl = DUI.lbl("0:00.0", 14)
    time_lbl.custom_minimum_size = Vector2(120, 0)
    trow.add_child(time_lbl)
    seek = DUI.slider(0, 1000, 1, 0, _on_seek)
    # scrubbing a PLAYING song restarted the audio on every slider event: pause while dragging
    seek.drag_started.connect(func():
        _drag = true
        _drag_resume = Music.playing
        if _drag_resume:
            Music.pause())
    seek.drag_ended.connect(func(_c):
        _drag = false
        if _drag_resume:
            _drag_resume = false
            Music.resume())
    trow.add_child(seek)
    v.add_child(trow)
    save_timer = Timer.new()
    save_timer.one_shot = true
    save_timer.wait_time = 0.8
    save_timer.timeout.connect(_save.bind(false))
    add_child(save_timer)
    Music.pause()
    Music.seek(0.0)
    _refresh()
    if not Settings.guide_seen:
        _show_guide.call_deferred()

func _group(parent: Control) -> HBoxContainer:
    var p := PanelContainer.new()
    var col := Color(1, 1, 1, 0.07) if DUI.dark() else Color(0.35, 0.45, 0.1, 0.12)
    p.add_theme_stylebox_override("panel", DUI.sb(col, 22, 4.0))
    var h := HBoxContainer.new()
    h.add_theme_constant_override("separation", 4)
    p.add_child(h)
    parent.add_child(p)
    return h

func _edit_btn(parent: Control, icon: String, tip_key: String, cb: Callable) -> Button:
    var b := DUI.tool_btn(icon, I18n.t(tip_key), 48)
    b.pressed.connect(cb)
    DUI.long_press(b, func(): _hint(I18n.t(tip_key)))
    parent.add_child(b)
    return b

## Short description of a tool: shown over the timeline for a few seconds, then gone.
func _hint(t: String) -> void:
    if hint_panel == null:
        return
    hint_lbl.text = t
    hint_panel.visible = true
    _hint_id += 1
    var id := _hint_id
    await get_tree().create_timer(2.6).timeout
    if id == _hint_id and is_instance_valid(hint_panel):
        hint_panel.visible = false

func _set_mode(m: String) -> void:
    var show_visual := m == "visual"
    if show_visual and visual == null:       # built on first use
        visual = VisualEditor.new()
        visual.app = app
        visual.level = level
        visual.sheet_host = self
        visual.changed.connect(_on_edited)
        notes_box.get_parent().add_child(visual)
        notes_box.get_parent().move_child(visual, notes_box.get_index() + 1)
    notes_box.visible = not show_visual
    tl.process_mode = Node.PROCESS_MODE_DISABLED if show_visual else Node.PROCESS_MODE_INHERIT
    if visual != null:
        visual.visible = show_visual
        if not show_visual:
            visual.close_sheet()
        else:
            visual.refresh()
    for k in mode_btns:
        DUI.style_btn(mode_btns[k], "chip_on" if k == m else "chip")

func _show_guide() -> void:
    Music.pause()
    EditorGuide.show_guide(self, func(): Settings.update("guide_seen", true))

## Selected tools, snap, metronome and the enabled state of every edit button.
func _refresh() -> void:
    for k in tool_btns:
        DUI.style_btn(tool_btns[k], "chip_on" if tl.cur_tool == k else "chip")
    snap_btn.text = "1/%d" % (tl.snap * 4)
    DUI.style_btn(met_btn, "chip_on" if tl.metronome else "chip")
    DUI.set_enabled(undo_btn, not tl.undo_stack.is_empty())
    DUI.set_enabled(redo_btn, not tl.redo_stack.is_empty())
    DUI.set_enabled(del_btn, not tl.sel.is_empty())
    DUI.set_enabled(dup_btn, not tl.sel.is_empty())
    DUI.set_enabled(all_btn, not level["notes"].is_empty())
    count_lbl.text = I18n.t("editor.count", [level["notes"].size()]) if tl.sel.is_empty() else I18n.t("editor.count_sel", [level["notes"].size(), tl.sel.size()])

func _set_tool(t: String) -> void:
    tl.set_tool(t)
    _hint(I18n.t("tip." + t))

func _cycle_snap() -> void:
    tl.snap = SNAPS[(SNAPS.find(tl.snap) + 1) % SNAPS.size()]
    _hint(I18n.t("tip.snap"))
    _refresh()

func _toggle_met() -> void:
    tl.metronome = not tl.metronome
    _hint(I18n.t("tip.metro"))
    _refresh()

func _toggle_play() -> void:
    if Music.playing:
        Music.pause()
    else:
        if Music.paused_pos() >= Music.duration() - 0.1:
            Music.seek(0.0)
        Music.resume()

func _on_seek(val: float) -> void:
    if not _upd:
        Music.seek(val / 1000.0 * Music.duration())

func _on_edited() -> void:
    save_timer.start()

func _save(toast: bool) -> void:
    var ok := Store.save_level(level)
    if toast:
        app.toast(I18n.t("editor.saved") if ok else I18n.t("err.save_level"))

func _process(_d: float) -> void:
    var t := Music.time()
    var dur := maxf(Music.duration(), 0.1)
    if not _drag:
        _upd = true
        seek.value = clampf(t / dur, 0.0, 1.0) * 1000.0
        _upd = false
    var stamp := "%d:%04.1f / %d:%02d" % [int(maxf(t, 0.0)) / 60, fmod(maxf(t, 0.0), 60.0), int(dur) / 60, int(dur) % 60]
    if time_lbl.text != stamp:
        time_lbl.text = stamp
    if visual != null and visual.visible:
        visual.refresh()
    var kind := "pause" if Music.playing else "play"
    if kind != _icon_kind:
        _icon_kind = kind
        var ic = play_btn.get_meta("icon")
        ic.kind = kind
        ic.queue_redraw()

func _open_sync() -> void:
    Music.pause()
    var c := VBoxContainer.new()
    c.add_theme_constant_override("separation", 10)
    c.add_child(DUI.lbl(I18n.t("editor.sync"), 26))
    var sp := SyncPanel.new()
    c.add_child(sp)
    sp.setup(level)
    sp.changed.connect(_on_edited)
    var done := DUI.btn(I18n.t("common.done"), "dark", 56)
    c.add_child(done)
    var layer := DUI.modal(self, c)
    done.pressed.connect(func():
        Music.pause()
        DUI.close(layer)
        tl.queue_redraw())

func _playtest() -> void:
    if _game != null:
        return
    Store.save_level(level)
    var pos := Music.time()
    Music.pause()
    # The timeline underneath must not run during the playtest: its _process used to keep playing
    # note clicks / the metronome on top of the game and redrawing every frame.
    tl.process_mode = Node.PROCESS_MODE_DISABLED
    set_process(false)
    if visual != null:
        visual.close_sheet()
        visual.back.show_time([], 0.0, false)     # releases the preview video while playing
    _game = TilesGame.new()
    _game.app = app
    add_child(_game)
    _game.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var g = _game
    _game.start(level, maxf(-2.0, pos - 2.0), false, func(): _end_playtest(g, pos))

func _end_playtest(g, pos: float) -> void:
    if is_instance_valid(g):
        g.queue_free()
    _game = null
    tl.process_mode = Node.PROCESS_MODE_DISABLED if visual != null and visual.visible else Node.PROCESS_MODE_INHERIT
    set_process(true)
    Music.stop()
    Music.seek(pos)
    tl.queue_redraw()

func on_back() -> void:
    if _game != null:
        _game.on_back()
        return
    if visual != null and visual.has_sheet():
        visual.close_sheet()
        return
    Music.stop()
    Store.save_level(level)
    app.pop_overlay(self)
    app.refresh()
