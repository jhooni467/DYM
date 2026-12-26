class_name VisualEditor
extends VBoxContainer
## "Visual" mode of the level editor: phone preview (tap an element to select, drag to move),
## actions for the selected layer, and the layer timeline. It edits level["events"] and
## level["colors"] only - notes are never touched here.

signal changed

const ADD := [["bg", "bg"], ["image", "picture"], ["video", "video"], ["gif", "gif"], ["text", "text"], ["effect", "sparkle"], ["color", "palette"]]
const ZOOMS := [8.0, 16.0, 32.0, 64.0]

var app
var level: Dictionary = {}
var sheet_host: Control = null
var events: Array = []
var sel := 0
var holder: Control
var screen: Control
var back: StageView
var lanes: Control
var front: StageView
var timeline: LayerTimeline
var sel_lbl: Label
var zoom_btn: Button
var undo_btn: Button
var action_btns: Array = []
var picker: FilePicker
var panel: Control = null          # ElementPanel or the level colour panel
var cur: Dictionary = {}
var _undo: Array = []
var _before_panel: Array = []
var _pending := ""                 # element type being added
var _pending_id := 0               # element whose media is being replaced
var _rev := 0
var _key := ""
var _drag := false
var _drag_began := false
var _tap_again := false
var _from := Vector2.ZERO
var _x0 := 0.0
var _y0 := 0.0

func _ready() -> void:
    add_theme_constant_override("separation", 8)
    size_flags_vertical = Control.SIZE_EXPAND_FILL
    events = VisualEvents.load_list(level.get("events", []))
    picker = FilePicker.new()
    add_child(picker)
    picker.picked.connect(_on_media)
    picker.failed.connect(func(m): app.toast(m))
    holder = Control.new()
    holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
    holder.custom_minimum_size = Vector2(0, 180)
    holder.resized.connect(_layout_screen)
    add_child(holder)
    screen = Control.new()
    screen.clip_contents = true
    holder.add_child(screen)
    back = StageView.new()
    lanes = Control.new()
    lanes.mouse_filter = Control.MOUSE_FILTER_IGNORE
    lanes.draw.connect(func(): draw_lanes(lanes, cur))
    front = StageView.new()
    front.back = false
    front.tex_cache = back.tex_cache
    for c in [back, lanes, front]:
        screen.add_child(c)
        c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var touch := Control.new()
    screen.add_child(touch)
    touch.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    touch.gui_input.connect(_preview_input)
    # add / colours / zoom / undo
    var top := HBoxContainer.new()
    top.add_theme_constant_override("separation", 6)
    add_child(top)
    var add := DUI.btn(I18n.t("visual.add"), "lime", 48, 17)
    add.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    add.pressed.connect(DUI.debounced(_add_menu))
    top.add_child(add)
    var colors := DUI.btn(I18n.t("visual.level_colors"), "chip", 48, 16)
    colors.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    colors.pressed.connect(DUI.debounced(_open_colors))
    top.add_child(colors)
    zoom_btn = DUI.btn("x16", "chip", 48, 15)
    zoom_btn.custom_minimum_size = Vector2(54, 48)
    zoom_btn.pressed.connect(func():
        timeline.span = ZOOMS[(ZOOMS.find(timeline.span) + 1) % ZOOMS.size()]
        zoom_btn.text = "x%d" % int(timeline.span)
        _touch())
    top.add_child(zoom_btn)
    undo_btn = DUI.tool_btn("undo", I18n.t("tip.undo"), 48)
    undo_btn.pressed.connect(undo)
    top.add_child(undo_btn)
    # actions for the selected layer
    sel_lbl = DUI.lbl("", 15)
    sel_lbl.clip_text = true
    sel_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    add_child(sel_lbl)
    var acts := HBoxContainer.new()
    acts.add_theme_constant_override("separation", 2)
    add_child(acts)
    for it in [["pencil", "act.edit", _edit], ["split", "act.split", _split], ["copy", "act.copy", _duplicate], ["info", "act.rename", _rename],
            ["up", "act.up", _move.bind(1)], ["down", "act.down", _move.bind(-1)], ["trash", "act.delete", _delete]]:
        var col := VBoxContainer.new()
        col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        col.add_theme_constant_override("separation", 1)
        var b := DUI.tool_btn(it[0], I18n.t(it[1]), 44)
        b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
        b.pressed.connect(DUI.debounced(it[2], 250))
        col.add_child(b)
        var cap := DUI.lbl(I18n.t(it[1]), 14)
        cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        cap.clip_text = true
        col.add_child(cap)
        acts.add_child(col)
        action_btns.append(b)
    timeline = LayerTimeline.new()
    timeline.picked.connect(func(id):
        sel = id
        _touch())
    timeline.open_requested.connect(func(id):
        sel = id
        _edit())
    timeline.hide_toggled.connect(_toggle_hidden)
    timeline.edit_begin.connect(_push)
    timeline.edited.connect(_commit)
    timeline.scrub.connect(func(beat): Music.seek(maxf(offset() + beat * spb(), 0.0)))
    timeline.custom_minimum_size = Vector2(0, LayerTimeline.RULER + LayerTimeline.ROW * 4.0)
    add_child(timeline)
    _layout_screen.call_deferred()
    _touch()

func _exit_tree() -> void:
    close_sheet()

func spb() -> float:
    return 60.0 / float(level["bpm"])

func offset() -> float:
    return float(level["offset"]) / 1000.0

func song_beats() -> float:
    return maxf((Music.duration() - offset()) / spb(), 1.0)

func beat_now() -> float:
    return maxf((Music.time() - offset()) / spb(), 0.0)

func base_palette() -> Dictionary:
    return LevelColors.palette(LevelColors.hex_of(level, Settings.skin))

func _layout_screen() -> void:
    var view := get_viewport_rect().size
    var ratio := view.x / maxf(view.y, 1.0)
    var h := holder.size.y
    var w := minf(h * ratio, holder.size.x)
    screen.size = Vector2(w, w / maxf(ratio, 0.1))
    screen.position = (holder.size - screen.size) * 0.5
    _touch()

func _touch() -> void:
    _rev += 1
    if sel_lbl == null:
        return
    var e := VisualEvents.by_id(events, sel)
    var has := not e.is_empty()
    if has:
        var row_name := ""
        for row in VisualEvents.tracks(events):
            if int(row["track"]) == int(e["track"]):
                row_name = LayerTimeline.layer_name(row)
        sel_lbl.text = I18n.t("visual.selected", [row_name, str(snappedf(float(e["b"]), 0.25))])
    else:
        sel_lbl.text = I18n.t("visual.count", [VisualEvents.tracks(events).size()])
    for b in action_btns:
        DUI.set_enabled(b, has)
    DUI.set_enabled(undo_btn, not _undo.is_empty())

## Called every frame by the editor while this mode is visible.
func refresh() -> void:
    if panel != null and is_instance_valid(panel):
        return
    var t := Music.time()
    var key := "%.3f|%d|%s|%d" % [t, _rev, screen.size, int(Music.playing)]
    if key == _key and not Music.playing:
        return
    _key = key
    var act := VisualEvents.active(events, t, offset(), spb(), Music.duration())
    cur = VisualEvents.palette(base_palette(), act)
    for stage in [back, front]:
        stage.offset_s = offset()
        stage.spb = spb()
    back.base_color = cur["bg"]
    back.show_time(act, t, Music.playing)
    front.show_time(act, t, Music.playing)
    lanes.queue_redraw()
    timeline.events = events
    timeline.sel = sel
    timeline.spb = spb()
    timeline.song_beats = song_beats()
    timeline.now = (t - offset()) / spb()
    timeline.queue_redraw()

## Frees the preview video players while something else is on screen; redraws afterwards.
func release_video() -> void:
    back.show_time([], 0.0, false)
    front.show_time([], 0.0, false)
    _touch()

## Lanes and notes of the level at the current time (also used by the element panel).
func draw_lanes(target: Control, pal: Dictionary) -> void:
    if pal.is_empty():
        return
    var w := target.size.x
    var h := target.size.y
    var lw := w / 4.0
    var hy := h * 0.78
    var th := h * 0.16
    var t := Music.time()
    var ft := 2.4 - 0.2 * float(Settings.speed)
    for i in range(1, 4):
        target.draw_rect(Rect2(i * lw - 1, 0, 2, h), pal["lane"])
    target.draw_rect(Rect2(0, hy - 2, w, 4), pal["line"])
    var sp := spb()
    for n in level["notes"]:
        var nt: float = offset() + float(n["t"]) * sp
        var ne: float = nt + float(n["l"]) * sp
        if ne < t - 0.1 or nt > t + ft:
            continue
        var by: float = hy - (nt - t) / ft * hy
        var is_long: bool = float(n["l"]) > 0.0
        var ty: float = by - th
        if is_long:
            ty = minf(hy - (ne - t) / ft * hy, by - th)
            by = minf(by, hy)
        if by - ty < 4.0:
            continue
        var r := Rect2(int(n["k"]) * lw + 3, ty, lw - 6, by - ty - 2)
        if is_long:
            NoteArt.draw_long(target, r, th, NoteArt.long_style(Settings.long_style), pal, NoteArt.NORMAL, 0.0, sp / ft * hy, Settings.tap_style)
        else:
            NoteArt.draw_tap(target, r, Settings.tap_style, pal, NoteArt.NORMAL)

## Tap an element in the preview to select it, drag to move it, tap it again to edit.
func _preview_input(ev: InputEvent) -> void:
    if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
        if ev.pressed:
            var id := front.hit(ev.position)
            if id == 0:
                id = back.hit(ev.position)
            _tap_again = id != 0 and id == sel
            if id != 0:
                sel = id
                timeline.reveal(id)
            _touch()
            var e := VisualEvents.by_id(events, sel)
            _drag = not e.is_empty() and e.has("x") and e["type"] != "effect" and e["type"] != "color" and (id != 0 or e["type"] == "bg")
            _drag_began = false
            _from = ev.position
            if _drag:
                _x0 = float(e["x"])
                _y0 = float(e["y"])
        else:
            if _drag_began:
                _commit()
            elif _tap_again:
                _edit()
            _drag = false
    elif ev is InputEventMouseMotion and _drag:
        var d: Vector2 = ev.position - _from
        if d.length() < 8.0 and not _drag_began:
            return
        var e2 := VisualEvents.by_id(events, sel)
        if e2.is_empty():
            return
        if not _drag_began:
            _drag_began = true
            _push()
        e2["x"] = clampf(_x0 + d.x / maxf(screen.size.x, 1.0), -1.0, 2.0)
        e2["y"] = clampf(_y0 + d.y / maxf(screen.size.y, 1.0), -1.0, 2.0)
        _touch()

# ---- history ---------------------------------------------------------------------------------------
func _copy() -> Array:
    return events.duplicate(true)

func _restore(list: Array) -> void:
    events.clear()
    events.append_array(list)

func _push() -> void:
    _undo.append({"events": _copy(), "colors": level.get("colors", {}).duplicate()})
    if _undo.size() > 40:
        _undo.pop_front()

func _commit() -> void:
    VisualEvents.normalize(events)
    level["events"] = events
    changed.emit()
    _touch()

func undo() -> void:
    if _undo.is_empty():
        return
    var step: Dictionary = _undo.pop_back()
    _restore(step["events"])
    level["colors"] = step["colors"]
    if VisualEvents.by_id(events, sel).is_empty():
        sel = 0
    _commit()

# ---- adding ----------------------------------------------------------------------------------------
func _add_menu() -> void:
    Music.pause()
    var c := VBoxContainer.new()
    c.add_theme_constant_override("separation", 10)
    c.add_child(DUI.lbl(I18n.t("visual.add_title"), 22))
    var g := GridContainer.new()
    g.columns = 3
    g.add_theme_constant_override("h_separation", 8)
    g.add_theme_constant_override("v_separation", 8)
    c.add_child(g)
    var close := DUI.btn(I18n.t("common.cancel"), "chip", 50)
    c.add_child(close)
    var layer := DUI.modal(sheet_host, c)
    for it in ADD:
        var col := VBoxContainer.new()
        col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        var b := DUI.tool_btn(it[1], I18n.t("ev." + it[0]), 72)
        b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
        col.add_child(b)
        var cap := DUI.lbl(I18n.t("ev." + it[0]), 15)
        cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        col.add_child(cap)
        g.add_child(col)
        b.pressed.connect(DUI.debounced(func():
            DUI.close(layer)
            _add(it[0])))
    close.pressed.connect(DUI.close.bind(layer))

func _add(type: String) -> void:
    if events.size() >= VisualEvents.MAX_EVENTS:
        app.toast(I18n.t("visual.limit", [VisualEvents.MAX_EVENTS]))
        return
    if type == "image" or type == "video" or type == "gif":
        _pending = type
        _pending_id = 0
        picker.pick_media(type)
        return
    _create(type, "")

func _create(type: String, asset: String) -> void:
    _push()
    var e := VisualEvents.add(events, type, snappedf(beat_now(), 0.25))
    if e.is_empty():
        _undo.pop_back()
        return
    if asset != "":
        e["asset"] = asset
    sel = int(e["id"])
    _open_panel(e, true)

## Replace the media of an element (from its panel).
func pick_media(id: int) -> void:
    var e := VisualEvents.by_id(events, id)
    if e.is_empty():
        return
    _pending = str(e["type"])
    _pending_id = id
    picker.pick_media("media" if e["type"] == "bg" else str(e["type"]))

func _on_media(uri: String) -> void:
    var ctl := {"cancel": false, "progress": 0.0, "stage": "copy"}
    var c := VBoxContainer.new()
    c.add_theme_constant_override("separation", 10)
    var l := DUI.wrap(DUI.lbl(I18n.t("visual.importing"), 18))
    c.add_child(l)
    var bar := ProgressBar.new()
    bar.show_percentage = false
    bar.max_value = 1.0
    bar.custom_minimum_size = Vector2(0, 16)
    c.add_child(bar)
    var stop := DUI.btn(I18n.t("common.cancel"), "chip", 50)
    stop.pressed.connect(func(): ctl["cancel"] = true)
    c.add_child(stop)
    var layer := DUI.modal(sheet_host, c)
    var tick := Timer.new()
    tick.wait_time = 0.1
    tick.autostart = true
    tick.timeout.connect(func():
        l.text = I18n.t("media.stage_" + str(ctl["stage"]))
        bar.value = float(ctl["progress"]))
    layer.add_child(tick)
    var r: Dictionary = await MediaStore.import_file(get_tree(), uri, ctl)
    if not is_inside_tree():
        return
    DUI.close(layer)
    if not r["ok"]:
        if str(r["error"]) != "":
            _message(str(r["error"]))
        return
    if str(r["note"]) != "":
        app.toast(str(r["note"]))
    if _pending_id != 0:
        var e := VisualEvents.by_id(events, _pending_id)
        if not e.is_empty():
            e["asset"] = r["path"]
            if e["type"] != "bg":
                e["type"] = str(r["media"])     # e.g. a GIF chosen where an image was
            if panel is ElementPanel:
                panel.media_changed()
    else:
        _create(str(r["media"]), str(r["path"]))

## Import errors stay on screen until read (a short toast was easy to miss).
func _message(text: String) -> void:
    var c := VBoxContainer.new()
    c.add_theme_constant_override("separation", 12)
    c.add_child(DUI.wrap(DUI.lbl(text, 17)))
    var ok := DUI.btn(I18n.t("common.close"), "dark", 52)
    c.add_child(ok)
    var layer := DUI.modal(sheet_host, c)
    ok.pressed.connect(DUI.close.bind(layer))

# ---- panel -----------------------------------------------------------------------------------------
func has_sheet() -> bool:
    return panel != null and is_instance_valid(panel)

## Closes an open panel keeping the changes (leaving the mode, playtest).
func close_sheet() -> void:
    if has_sheet():
        if panel is ElementPanel:
            panel.accept()
        else:
            panel.queue_free()
    panel = null

## Android back while a panel is open.
func handle_back() -> void:
    if has_sheet() and panel.has_method("handle_back"):
        panel.handle_back()
    else:
        close_sheet()

func _open_panel(e: Dictionary, is_new: bool) -> void:
    Music.pause()
    close_sheet()
    _before_panel = _copy()
    var p := ElementPanel.new()
    p.editor = self
    p.element = e
    p.is_new = is_new
    panel = p
    sheet_host.add_child(p)
    p.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    release_video()

func panel_closed(_element: Dictionary, snapshot: Dictionary, is_new: bool, accepted: bool) -> void:
    panel = null
    if accepted:
        if is_new:
            pass                       # the step was pushed when the element was added
        elif _element != snapshot:
            var prev := _before_panel.duplicate(true)
            for e in prev:
                if int(e["id"]) == int(snapshot["id"]):
                    e.merge(snapshot, true)
            _undo.append({"events": prev, "colors": level.get("colors", {}).duplicate()})
    elif is_new and not _undo.is_empty():
        _undo.pop_back()
    if VisualEvents.by_id(events, sel).is_empty():
        sel = 0
    _commit()
    if timeline != null and sel != 0:
        timeline.events = events
        timeline.reveal(sel)

# ---- layer actions ---------------------------------------------------------------------------------
func _edit() -> void:
    var e := VisualEvents.by_id(events, sel)
    if not e.is_empty():
        _open_panel(e, false)

func _split() -> void:
    var e := VisualEvents.by_id(events, sel)
    if e.is_empty():
        return
    var beat := snappedf(beat_now(), 0.25)
    for o in events:          # use the clip of this layer that is under the playhead
        if int(o["track"]) == int(e["track"]) and beat > float(o["b"]) and (float(o["d"]) <= 0.0 or beat < float(o["b"]) + float(o["d"])):
            e = o
    _push()
    var second := VisualEvents.split(events, int(e["id"]), beat, spb(), song_beats())
    if second == 0:
        _undo.pop_back()
        app.toast(I18n.t("visual.split_hint"))
        return
    sel = second
    _commit()

func _duplicate() -> void:
    _push()
    var id := VisualEvents.duplicate_clip(events, sel)
    if id == 0:
        _undo.pop_back()
        return
    sel = id
    _commit()
    timeline.events = events
    timeline.reveal(id)

func _move(dir: int) -> void:
    var e := VisualEvents.by_id(events, sel)
    if e.is_empty():
        return
    _push()
    if not VisualEvents.move_layer(events, int(e["track"]), dir):
        _undo.pop_back()
        return
    _commit()
    timeline.events = events
    timeline.reveal(sel)

func _toggle_hidden(track: int) -> void:
    _push()
    for e in events:
        if int(e["track"]) == track:
            var now_hidden: bool = not bool(e["hidden"])
            VisualEvents.set_track(events, track, "hidden", now_hidden)
            break
    _commit()

func _delete() -> void:
    if VisualEvents.by_id(events, sel).is_empty():
        return
    _push()
    VisualEvents.remove_clip(events, sel)
    sel = 0
    _commit()

func _rename() -> void:
    var e := VisualEvents.by_id(events, sel)
    if e.is_empty():
        return
    var track := int(e["track"])
    var c := VBoxContainer.new()
    c.add_theme_constant_override("separation", 10)
    c.add_child(DUI.lbl(I18n.t("visual.rename_title"), 22))
    var edit := LineEdit.new()
    edit.text = str(e["name"])
    edit.max_length = 30
    edit.custom_minimum_size = Vector2(0, 54)
    edit.add_theme_font_size_override("font_size", 18)
    edit.add_theme_stylebox_override("normal", DUI.sb(DUI.card(), 18, 12.0))
    edit.add_theme_stylebox_override("focus", DUI.sb(DUI.card(), 18, 12.0))
    edit.add_theme_color_override("font_color", DUI.fg())
    c.add_child(edit)
    var ok := DUI.btn(I18n.t("common.done"), "dark", 52)
    c.add_child(ok)
    var layer := DUI.modal(sheet_host, c)
    ok.pressed.connect(DUI.debounced(func():
        _push()
        VisualEvents.set_track(events, track, "name", edit.text.strip_edges())
        DUI.close(layer)
        _commit()))

# ---- level colours ---------------------------------------------------------------------------------
func _open_colors() -> void:
    Music.pause()
    close_sheet()
    var p := LevelColorsPanel.new()
    p.editor = self
    panel = p
    sheet_host.add_child(p)
    p.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func set_level_colors(hex: Dictionary) -> void:
    level["colors"] = hex
    changed.emit()
    _touch()

func colors_closed(before: Dictionary, accepted: bool) -> void:
    panel = null
    if accepted:
        if level.get("colors", {}) != before:
            _undo.append({"events": _copy(), "colors": before})
    else:
        level["colors"] = before
        changed.emit()
    _touch()
