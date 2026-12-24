class_name SyncPanel
extends VBoxContainer
## BPM + offset controls shared by the creator wizard and the editor.

signal changed

var level: Dictionary
var bpm_spin: Stepper
var off_spin: Stepper
var status: Label
var prog: ProgressBar
var detect_btn: Button
var metro := false
var _lastb := -9999
var _busy := false

func _b(text: String, cb: Callable) -> Button:
    var b := DUI.btn(text, "chip", 52, 17)
    b.pressed.connect(cb)
    return b

func setup(lv: Dictionary) -> void:
    level = lv
    add_theme_constant_override("separation", 10)
    add_child(DUI.lbl(I18n.t("sync.bpm"), 16))
    var r := HBoxContainer.new()
    r.add_theme_constant_override("separation", 8)
    add_child(r)
    bpm_spin = Stepper.make(30, 300, 0.1, float(lv["bpm"]))
    bpm_spin.value_changed.connect(func(x: float):
        level["bpm"] = x
        changed.emit())
    r.add_child(bpm_spin)
    r.add_child(_b("1/2", func(): bpm_spin.set_to(bpm_spin.value * 0.5)))
    r.add_child(_b("x2", func(): bpm_spin.set_to(bpm_spin.value * 2.0)))
    detect_btn = DUI.btn(I18n.t("sync.detect"), "lime", 56, 18)
    detect_btn.pressed.connect(DUI.debounced(detect))
    add_child(detect_btn)
    prog = ProgressBar.new()
    prog.visible = false
    prog.show_percentage = false
    prog.custom_minimum_size = Vector2(0, 14)
    add_child(prog)
    status = DUI.wrap(DUI.lbl(I18n.t("sync.note"), 15))
    add_child(status)
    add_child(DUI.wrap(DUI.lbl(I18n.t("sync.offset"), 16)))
    off_spin = Stepper.make(-2000, 10000, 1, float(lv["offset"]))
    off_spin.value_changed.connect(func(x: float):
        level["offset"] = x
        changed.emit())
    add_child(off_spin)
    var o := HBoxContainer.new()
    o.add_theme_constant_override("separation", 8)
    add_child(o)
    for d in [-100, -10, 10, 100]:
        var nudge := _b(("+%d" if d > 0 else "%d") % d, func(): off_spin.set_to(off_spin.value + d))
        nudge.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        o.add_child(nudge)
    var pr := HBoxContainer.new()
    pr.add_theme_constant_override("separation", 8)
    add_child(pr)
    var pv := DUI.btn(I18n.t("sync.preview"), "dark", 52, 16)
    pv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    pv.pressed.connect(func(): Music.toggle())
    pr.add_child(pv)
    # toggle chip instead of a CheckBox: the default CheckBox theme colours were unreadable on the mint card
    var mc := DUI.btn(I18n.t("sync.metronome"), "chip", 52, 16)
    mc.pressed.connect(func():
        metro = not metro
        DUI.style_btn(mc, "chip_on" if metro else "chip")
        FX.pop(mc))
    pr.add_child(mc)

func _process(_d: float) -> void:
    if not metro or not Music.playing or level.is_empty():
        _lastb = -9999
        return
    var b := int(floor((Music.time() - float(level["offset"]) / 1000.0) * float(level["bpm"]) / 60.0))
    if _lastb == -9999:
        _lastb = b
    elif b > _lastb:
        Music.blip(1000.0 if b % 4 == 0 else 700.0)
        _lastb = b

func detect() -> void:
    if _busy or Music.stream == null:
        return
    if not Music.stream.get_length() > 1.0:
        status.text = I18n.t("sync.fail")
        return
    _busy = true
    Music.stop()
    detect_btn.disabled = true
    prog.visible = true
    prog.value = 0.0
    status.text = I18n.t("sync.analyzing")
    var a := BpmAnalyzer.new()
    add_child(a)
    a.progress.connect(func(f: float): prog.value = f * 100.0)
    a.run(Music.stream)
    var r: Dictionary = await a.finished
    a.queue_free()
    prog.visible = false
    detect_btn.disabled = false
    _busy = false
    if not r.get("ok", false):
        status.text = I18n.t("sync.fail")
        return
    bpm_spin.set_to(float(r["bpm"]))
    off_spin.set_to(float(r["offset_ms"]))
    var c: float = r["confidence"]
    var tier := I18n.t("sync.conf_high") if c > 0.66 else (I18n.t("sync.conf_med") if c > 0.33 else I18n.t("sync.conf_low"))
    status.text = I18n.t("sync.result", [float(r["bpm"]), tier, float(r["half"]), float(r["double"])])
    changed.emit()
