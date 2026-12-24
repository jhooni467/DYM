class_name VisualEditor
extends VBoxContainer
## The "Visual" mode of the level editor: phone-shaped live preview, category buttons, event
## timeline and a property sheet. It edits level["events"] only - notes are never modified here.

signal changed

const ICONS := {"bg": "bg", "video": "video", "effect": "sparkle", "color": "palette", "text": "text", "image": "picture"}
const SWATCHES := ["ffffff", "151815", "b4d84a", "ee5a5a", "f2a63c", "f2e14e", "35b37e", "2bb7c9", "4f7df0", "3b2a6e", "c95cf0", "ff7ab6"]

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
var track: EventTrack
var sel_lbl: Label
var props_btn: Button
var dup_btn: Button
var del_btn: Button
var undo_btn: Button
var picker: FilePicker
var sheet: Control = null
var cur: Dictionary = {}
var _undo: Array = []
var _pending := ""
var _pending_id := 0
var _rev := 0
var _key := ""
var _drag := false
var _drag_began := false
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
    holder.custom_minimum_size = Vector2(0, 200)
    holder.resized.connect(_layout_screen)
    add_child(holder)
    screen = Control.new()
    screen.clip_contents = true
    holder.add_child(screen)
    back = StageView.new()
    screen.add_child(back)
    lanes = Control.new()
    lanes.mouse_filter = Control.MOUSE_FILTER_IGNORE
    lanes.draw.connect(_draw_lanes)
    screen.add_child(lanes)
    front = StageView.new()
    front.back = false
    front.tex_cache = back.tex_cache
    screen.add_child(front)
    for c in [back, lanes, front]:
        c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var touch := Control.new()
    screen.add_child(touch)
    touch.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    touch.gui_input.connect(_preview_input)
    var cats := HBoxContainer.new()
    cats.alignment = BoxContainer.ALIGNMENT_CENTER
    cats.add_theme_constant_override("separation", 4)
    add_child(cats)
    for type in VisualEvents.TYPES:
        var col := VBoxContainer.new()
        col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        col.add_theme_constant_override("separation", 2)
        var b := DUI.tool_btn(str(ICONS[type]), I18n.t("ev." + type), 48)
        b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
        b.pressed.connect(DUI.debounced(_add.bind(type)))
        col.add_child(b)
        var cap := DUI.lbl(I18n.t("ev." + type), 14)
        cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        col.add_child(cap)
        cats.add_child(col)
    track = EventTrack.new()
    track.picked.connect(func(id):
        sel = id
        _touch())
    track.edit_begin.connect(_push)
    track.edited.connect(_commit)
    track.scrub.connect(func(beat): Music.seek(maxf(_offset() + beat * _spb(), 0.0)))
    add_child(track)
    var bar := HBoxContainer.new()
    bar.add_theme_constant_override("separation", 6)
    add_child(bar)
    sel_lbl = DUI.lbl("", 15)
    sel_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    sel_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    sel_lbl.clip_text = true
    sel_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    bar.add_child(sel_lbl)
    props_btn = _bar_btn(bar, "gear", "visual.props", _open_sheet)
    dup_btn = _bar_btn(bar, "copy", "visual.duplicate", _duplicate)
    del_btn = _bar_btn(bar, "trash", "visual.delete", _delete)
    undo_btn = _bar_btn(bar, "undo", "tip.undo", undo)
    _layout_screen.call_deferred()
    _touch()

func _exit_tree() -> void:
    close_sheet()

func _bar_btn(parent: Control, icon: String, tip: String, cb: Callable) -> Button:
    var b := DUI.tool_btn(icon, I18n.t(tip), 46)
    b.pressed.connect(cb)
    parent.add_child(b)
    return b

func _spb() -> float:
    return 60.0 / float(level["bpm"])

func _offset() -> float:
    return float(level["offset"]) / 1000.0

func _beat_now() -> float:
    return maxf((Music.time() - _offset()) / _spb(), 0.0)

func _ev(id: int) -> Dictionary:
    for e in events:
        if int(e["id"]) == id:
            return e
    return {}

func _layout_screen() -> void:
    var view := get_viewport_rect().size
    var ratio := view.x / maxf(view.y, 1.0)
    var h := holder.size.y
    var w := minf(h * ratio, holder.size.x)
    h = w / maxf(ratio, 0.1)
    screen.size = Vector2(w, h)
    screen.position = (holder.size - screen.size) * 0.5
    _touch()

## Something changed: redraw on the next frame.
func _touch() -> void:
    _rev += 1
    _update_bar()

func _update_bar() -> void:
    if sel_lbl == null:
        return
    var e := _ev(sel)
    var has := not e.is_empty()
    sel_lbl.text = I18n.t("visual.selected", [I18n.t("ev." + str(e["type"])), str(snappedf(float(e["b"]), 0.25))]) if has else I18n.t("visual.count", [events.size()])
    DUI.set_enabled(props_btn, has)
    DUI.set_enabled(dup_btn, has)
    DUI.set_enabled(del_btn, has)
    DUI.set_enabled(undo_btn, not _undo.is_empty())

## Called every frame by the editor while this mode is visible.
func refresh() -> void:
    var t := Music.time()
    var key := "%.3f|%d|%s|%d" % [t, _rev, screen.size, int(Music.playing)]
    if key == _key and not Music.playing:
        return
    _key = key
    var sname: String = str(level.get("skin", ""))
    var base: Dictionary = DUI.SKINS[sname] if DUI.SKINS.has(sname) else DUI.SKINS[Settings.skin]
    var act := VisualEvents.active(events, t, _offset(), _spb(), Music.duration())
    cur = VisualEvents.palette(base, act)
    for stage in [back, front]:
        stage.offset_s = _offset()
        stage.spb = _spb()
    back.base_color = cur["bg"]
    back.show_time(act, t, Music.playing)
    front.show_time(act, t, Music.playing)
    lanes.queue_redraw()
    track.events = events
    track.sel = sel
    track.now = (t - _offset()) / _spb()
    track.queue_redraw()

func _draw_lanes() -> void:
    if cur.is_empty():
        return
    var w := lanes.size.x
    var h := lanes.size.y
    var lw := w / 4.0
    var hy := h * 0.78
    var th := h * 0.16
    var t := Music.time()
    var ft := 2.4 - 0.2 * float(Settings.speed)
    for i in range(1, 4):
        lanes.draw_rect(Rect2(i * lw - 1, 0, 2, h), cur["lane"])
    lanes.draw_rect(Rect2(0, hy - 2, w, 4), cur["line"])
    var spb := _spb()
    for n in level["notes"]:
        var nt: float = _offset() + float(n["t"]) * spb
        var ne: float = nt + float(n["l"]) * spb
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
            NoteArt.draw_long(lanes, r, th, NoteArt.long_style(Settings.long_style), cur, NoteArt.NORMAL, 0.0, spb / ft * hy, Settings.tap_style)
        else:
            NoteArt.draw_tap(lanes, r, Settings.tap_style, cur, NoteArt.NORMAL)

## Drag the selected text / image / background / video directly on the preview.
func _preview_input(ev: InputEvent) -> void:
    var e := _ev(sel)
    if e.is_empty() or e["type"] == "color" or e["type"] == "effect":
        return
    if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
        if ev.pressed:
            _drag = true
            _drag_began = false
            _from = ev.position
            _x0 = float(e["x"])
            _y0 = float(e["y"])
        else:
            if _drag_began:
                _commit()
            _drag = false
    elif ev is InputEventMouseMotion and _drag:
        var d: Vector2 = ev.position - _from
        if d.length() < 6.0 and not _drag_began:
            return
        if not _drag_began:
            _drag_began = true
            _push()
        e["x"] = clampf(_x0 + d.x / maxf(screen.size.x, 1.0), -1.0, 2.0)
        e["y"] = clampf(_y0 + d.y / maxf(screen.size.y, 1.0), -1.0, 2.0)
        _touch()

# ---- editing -----------------------------------------------------------------------------------
func _push() -> void:
    _undo.append(events.duplicate(true))
    if _undo.size() > 50:
        _undo.pop_front()

func _commit() -> void:
    level["events"] = events
    changed.emit()
    _touch()

func undo() -> void:
    if _undo.is_empty():
        return
    close_sheet()
    events = _undo.pop_back()
    if _ev(sel).is_empty():
        sel = 0
    _commit()

func _add(type: String) -> void:
    close_sheet()
    Music.pause()
    if events.size() >= VisualEvents.MAX_EVENTS:
        app.toast(I18n.t("visual.limit", [VisualEvents.MAX_EVENTS]))
        return
    if type == "image" or type == "video":
        _pending = type
        _pending_id = 0
        picker.pick_media(type)
        return
    _create(type, "")

func _create(type: String, asset: String) -> void:
    _push()
    var e := VisualEvents.make(type, VisualEvents.next_id(events), snappedf(_beat_now(), 0.25))
    if asset != "":
        e["asset"] = asset
    if type == "text":
        e["text"] = I18n.t("visual.sample_text")
    events.append(e)
    sel = int(e["id"])
    _commit()
    _open_sheet()

func _on_media(uri: String) -> void:
    var kind := "video" if _pending == "video" else "image"
    var want := _pending
    var target := _pending_id
    app.toast(I18n.t("visual.importing"))
    var r: Dictionary = await MediaStore.import_file(get_tree(), uri, kind)
    if not is_inside_tree():
        return
    if not r["ok"]:
        app.toast(str(r["error"]))
        return
    if target != 0:
        var e := _ev(target)
        if not e.is_empty():
            _push()
            e["asset"] = r["path"]
            _commit()
            _open_sheet()
    else:
        _create(want, str(r["path"]))

func _duplicate() -> void:
    var e := _ev(sel)
    if e.is_empty() or events.size() >= VisualEvents.MAX_EVENTS:
        return
    close_sheet()
    _push()
    var copy := e.duplicate()
    copy["id"] = VisualEvents.next_id(events)
    copy["b"] = float(e["b"]) + (float(e["d"]) if float(e["d"]) > 0.0 else 4.0)
    events.append(copy)
    sel = int(copy["id"])
    _commit()

func _delete() -> void:
    var e := _ev(sel)
    if e.is_empty():
        return
    close_sheet()
    _push()
    for i in range(events.size() - 1, -1, -1):
        if int(events[i]["id"]) == sel:
            events.remove_at(i)
    sel = 0
    _commit()

# ---- property sheet ------------------------------------------------------------------------------
func has_sheet() -> bool:
    return sheet != null and is_instance_valid(sheet)

func close_sheet() -> void:
    if has_sheet():
        sheet.queue_free()
    sheet = null

func _open_sheet() -> void:
    close_sheet()
    var e := _ev(sel)
    if e.is_empty():
        return
    Music.pause()
    var panel := DUI.panel(DUI.bg(), 28, 14.0)
    sheet = panel
    sheet_host.add_child(panel)
    panel.anchor_left = 0.0
    panel.anchor_right = 1.0
    panel.anchor_top = 0.5
    panel.anchor_bottom = 1.0
    panel.offset_left = 4.0
    panel.offset_right = -4.0
    panel.offset_top = 0.0
    panel.offset_bottom = -app.bot_inset
    var outer := VBoxContainer.new()
    outer.add_theme_constant_override("separation", 8)
    panel.add_child(outer)
    var head := HBoxContainer.new()
    var title := DUI.lbl(I18n.t("ev." + str(e["type"])), 22)
    title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    head.add_child(title)
    var done := DUI.tool_btn("check", I18n.t("common.done"), 48, true)
    done.pressed.connect(close_sheet)
    head.add_child(done)
    outer.add_child(head)
    var sc := SwipeScroll.new()
    sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
    outer.add_child(sc)
    var v := VBoxContainer.new()
    v.add_theme_constant_override("separation", 10)
    v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    sc.add_child(v)
    var st := {"pushed": false}
    var apply := func(key: String, value):
        if not st["pushed"]:
            _push()
            st["pushed"] = true
        e[key] = value
        _commit()
    _fields(v, e, apply)

func _media_button(v: VBoxContainer, e: Dictionary, kind: String, text_key: String) -> void:
    var b := DUI.btn(I18n.t(text_key), "lime", 52, 16)
    b.pressed.connect(DUI.debounced(func():
        _pending = kind
        _pending_id = int(e["id"])
        picker.pick_media(kind)))
    v.add_child(b)

func _choice(v: VBoxContainer, title: String, e: Dictionary, key: String, values: Array, prefix: String, preview: String, cols: int, apply: Callable) -> void:
    var labels := {}
    for x in values:
        labels[x] = "" if preview == "color" else I18n.t(prefix + str(x))
    v.add_child(DUI.lbl(title, 16))
    v.add_child(DUI.options(values, e[key], labels, preview, cols, func(o): apply.call(key, o)))

func _range(v: VBoxContainer, title: String, e: Dictionary, key: String, mn: float, mx: float, step: float, apply: Callable) -> void:
    v.add_child(DUI.lbl(title, 16))
    v.add_child(DUI.slider(mn, mx, step, float(e[key]), func(x): apply.call(key, x)))

func _number(v: VBoxContainer, title: String, e: Dictionary, key: String, mn: float, mx: float, step: float, apply: Callable) -> void:
    v.add_child(DUI.wrap(DUI.lbl(title, 16)))
    var s := Stepper.make(mn, mx, step, float(e[key]))
    s.value_changed.connect(func(x): apply.call(key, int(x) if key == "layer" else x))
    v.add_child(s)

func _placement(v: VBoxContainer, e: Dictionary, apply: Callable, centred: bool) -> void:
    var lo := 0.0 if centred else -0.5
    var hi := 1.0 if centred else 0.5
    _range(v, I18n.t("visual.pos_x"), e, "x", lo, hi, 0.01, apply)
    _range(v, I18n.t("visual.pos_y"), e, "y", lo, hi, 0.01, apply)

func _fields(v: VBoxContainer, e: Dictionary, apply: Callable) -> void:
    var type: String = e["type"]
    if type == "bg":
        _choice(v, I18n.t("visual.preset"), e, "preset", VisualEvents.PRESETS, "preset.", "", 3, func(key, value):
            apply.call("asset", "")
            apply.call(key, value))
        _media_button(v, e, "image", "visual.own_image")
        if str(e["asset"]) != "":
            _choice(v, I18n.t("visual.fit"), e, "fit", ["cover", "contain"], "fit.", "", 2, apply)
            _placement(v, e, apply, false)
            _range(v, I18n.t("visual.scale"), e, "scale", 0.5, 3.0, 0.05, apply)
    elif type == "video":
        _media_button(v, e, "video", "visual.change_video")
        v.add_child(DUI.wrap(DUI.dim(I18n.t("visual.video_note"))))
        v.add_child(DUI.switch_row(I18n.t("visual.loop"), bool(e["loop"]), func(on): apply.call("loop", on)))
        _choice(v, I18n.t("visual.fit"), e, "fit", ["cover", "contain"], "fit.", "", 2, apply)
        _range(v, I18n.t("visual.scale"), e, "scale", 0.5, 3.0, 0.05, apply)
        _placement(v, e, apply, false)
    elif type == "effect":
        _choice(v, I18n.t("visual.kind"), e, "kind", VisualEvents.EFFECTS, "fx.", "", 3, apply)
        _choice(v, I18n.t("visual.color"), e, "color", SWATCHES, "", "color", 6, apply)
        _range(v, I18n.t("visual.intensity"), e, "intensity", 0.0, 1.0, 0.05, apply)
    elif type == "color":
        _choice(v, I18n.t("visual.target"), e, "target", VisualEvents.TARGETS, "target.", "", 3, apply)
        _choice(v, I18n.t("visual.color"), e, "color", SWATCHES, "", "color", 6, apply)
        v.add_child(DUI.wrap(DUI.dim(I18n.t("visual.color_note"))))
    elif type == "text":
        v.add_child(DUI.lbl(I18n.t("visual.text"), 16))
        var edit := LineEdit.new()
        edit.text = str(e["text"])
        edit.max_length = 120
        edit.custom_minimum_size = Vector2(0, 52)
        edit.add_theme_font_override("font", DUI.font("bold"))
        edit.add_theme_font_size_override("font_size", 18)
        edit.add_theme_stylebox_override("normal", DUI.sb(DUI.card(), 18, 12.0))
        edit.add_theme_stylebox_override("focus", DUI.sb(DUI.card(), 18, 12.0))
        edit.add_theme_color_override("font_color", DUI.fg())
        edit.text_changed.connect(func(tx): apply.call("text", tx))
        # the on-screen keyboard covers the lower half: move the sheet up while typing
        edit.focus_entered.connect(func(): _sheet_at(0.0, 0.5))
        edit.focus_exited.connect(func(): _sheet_at(0.5, 1.0))
        v.add_child(edit)
        _range(v, I18n.t("visual.size"), e, "size", 16, 80, 1, func(key, value): apply.call(key, int(value)))
        _choice(v, I18n.t("visual.color"), e, "color", SWATCHES, "", "color", 6, apply)
        _choice(v, I18n.t("visual.align"), e, "align", ["left", "center", "right"], "align.", "", 3, apply)
        _choice(v, I18n.t("visual.anim_in"), e, "anim_in", VisualEvents.ANIMS, "anim.", "", 2, apply)
        _choice(v, I18n.t("visual.anim_out"), e, "anim_out", VisualEvents.ANIMS, "anim.", "", 2, apply)
        _placement(v, e, apply, true)
    elif type == "image":
        _media_button(v, e, "image", "visual.change_image")
        _range(v, I18n.t("visual.width"), e, "scale", 0.1, 1.5, 0.05, apply)
        _placement(v, e, apply, true)
        _range(v, I18n.t("visual.rotation"), e, "rot", -180, 180, 5, apply)
        v.add_child(DUI.switch_row(I18n.t("visual.front"), bool(e["front"]), func(on): apply.call("front", on)))
    _number(v, I18n.t("visual.start"), e, "b", 0, 100000, 0.25, apply)
    _number(v, I18n.t("visual.length"), e, "d", 0, 100000, 0.5, apply)
    _number(v, I18n.t("visual.layer"), e, "layer", -10, 10, 1, apply)
    _range(v, I18n.t("visual.opacity"), e, "alpha", 0.0, 1.0, 0.05, apply)
    if not (type == "effect" and str(e["kind"]) == "flash"):
        _range(v, I18n.t("visual.fade_in"), e, "fade_in", 0.0, 4.0, 0.1, apply)
        _range(v, I18n.t("visual.fade_out"), e, "fade_out", 0.0, 4.0, 0.1, apply)

func _sheet_at(top: float, bottom: float) -> void:
    if has_sheet():
        sheet.anchor_top = top
        sheet.anchor_bottom = bottom
        sheet.offset_top = app.top_inset if top == 0.0 else 0.0
        sheet.offset_bottom = 0.0 if top == 0.0 else -app.bot_inset
