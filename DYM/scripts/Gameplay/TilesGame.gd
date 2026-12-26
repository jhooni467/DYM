class_name TilesGame
extends Control
## Tiles gameplay pack: 4 lanes, tap + long notes. All judging uses Music.time() (the AudioClock),
## never accumulated frame delta. Input -> InputRouter (TouchTracker + Judge, unit-tested);
## drawing -> NoteArt (skins; draw-only, can never change timing / hit areas / scoring).

const EMULATED := -1       # InputEvent.device of events Godot synthesises (touch <-> mouse)
const MOUSE_IDX := 1000    # pseudo pointer index for a real mouse
const COUNTDOWN_MS := 1500
const VICTORY_SFX := "res://assets/audio/victory.wav"

var app
var level: Dictionary = {}
var record := true
var on_exit: Callable
var router := InputRouter.new()
var j: Judge = router.judge
var spb := 0.5
var ft := 1.4
var from_t := 0.0
var end_t := 0.0
var flash := [0.0, 0.0, 0.0, 0.0]
var judge_text := ""
var judge_time := 0.0
var parts: Array = []
var paused := false
var finished := false
var sk: Dictionary = {}
var tap_style := "block"
var long_style := "solid"
var layer: Control = null
var closing := false
var cd_end_ms := 0
var flow := LevelFlow.new()
var outro := ""            # "" while playing, then "victory" / "defeat"
var outro_ms := 0
var outro_end_ms := 0
var results_shown := false
var reached := 0.0         # fraction of the song reached when the run ended
var fx_node: Control = null
var pause_btn: Button = null
var events: Array = []
var cur: Dictionary = {}       # palette with the level's colour events applied
var stage_back: StageView = null
var stage_front: StageView = null
var hud: Control = null
var bursts: Array = []         # hit animations [{lane, ms}]
## Tests / headless runs can replace the song clock with their own Callable.
var clock := Callable()

func _ready() -> void:
    mouse_filter = Control.MOUSE_FILTER_STOP
    clip_contents = true
    # draw order: stage (behind) -> lanes + notes (this node) -> front stage -> HUD -> buttons
    stage_back = StageView.new()
    stage_back.show_behind_parent = true
    add_child(stage_back)
    stage_back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    stage_front = StageView.new()
    stage_front.back = false
    add_child(stage_front)
    stage_front.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    hud = Control.new()
    hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
    add_child(hud)
    hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    hud.draw.connect(_draw_hud)
    var pb := DUI.icon_btn("pause", 52, Color(0, 0, 0, 0.55), DUI.PAPER)
    pb.anchor_left = 1.0
    pb.anchor_right = 1.0
    pb.offset_left = -64
    pb.offset_right = -18
    pb.offset_top = app.top_inset + 12
    pb.offset_bottom = app.top_inset + 58
    pb.pressed.connect(pause)
    add_child(pb)
    pause_btn = pb
    Music.app_paused.connect(pause)

func start(lv: Dictionary, from: float, rec: bool, cb: Callable) -> void:
    level = lv
    record = rec
    on_exit = cb
    from_t = from
    spb = 60.0 / float(lv["bpm"])
    ft = 2.4 - 0.2 * float(Settings.speed)
    sk = LevelColors.palette(LevelColors.hex_of(lv, Settings.skin))
    tap_style = NoteArt.tap_style(Settings.tap_style)
    long_style = NoteArt.long_style(Settings.long_style)
    j.build(lv["notes"], float(lv["offset"]) / 1000.0, spb, from)
    router.reset()
    end_t = (float(j.notes.back()["e"]) if j.total > 0 else from + 2.0) + 1.5
    parts.clear()
    flash = [0.0, 0.0, 0.0, 0.0]
    paused = false
    finished = false
    closing = false
    cd_end_ms = 0
    judge_time = 0.0
    if layer != null:
        layer.queue_free()
        layer = null
    flow.start(end_t)
    j.fail_enabled = Settings.can_fail        # also in the editor playtest: 3 mistakes end the run
    outro = ""
    results_shown = false
    pause_btn.visible = true
    if fx_node != null and is_instance_valid(fx_node):
        fx_node.queue_free()
    fx_node = null
    Music.stop_sfx()
    events = VisualEvents.load_list(lv.get("events", [])) if Settings.level_fx else []
    stage_back.preload_assets(events)
    stage_front.tex_cache = stage_back.tex_cache
    for stage in [stage_back, stage_front]:
        stage.offset_s = float(lv["offset"]) / 1000.0
        stage.spb = spb
    bursts.clear()
    stage_back._drop_video()      # a replay starts its video from the beginning again
    Music.play(from)
    _sync_stage(from, false)

## Game time = heard song position minus the user's latency correction; keeps advancing after the
## audio has ended (LevelFlow) so the last notes are always resolved.
func _now() -> float:
    var t: float = float(clock.call()) if clock.is_valid() else Music.time()
    return flow.game_time(t - float(Settings.latency_ms) / 1000.0, Music.ended, Time.get_ticks_usec())

# ---- input ------------------------------------------------------------------------------------
func _gui_input(ev: InputEvent) -> void:
    if ev is InputEventScreenTouch:
        if ev.pressed:
            _down(ev.index, ev.position)
        else:
            _up(ev.index, bool(ev.canceled))
    elif ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT and ev.device != EMULATED:
        if ev.pressed:
            _down(MOUSE_IDX, ev.position)
        else:
            _up(MOUSE_IDX, false)

func _down(idx: int, pos: Vector2) -> void:
    if paused or finished:
        return
    var lane := clampi(int(pos.x / (size.x / 4.0)), 0, 3)
    var r := router.on_down(idx, lane, Time.get_ticks_usec(), _now())
    var kind: String = r["kind"]
    if kind == "ignored":
        return
    if kind == "empty":
        flash[lane] = 0.4
        return
    flash[lane] = 1.0
    if kind == "rehold":
        return
    var perfect: bool = r["perfect"]
    judge_text = I18n.t("game.perfect") if perfect else I18n.t("game.good")
    judge_time = 0.5
    Music.blip(880.0 if perfect else 660.0)
    if Settings.anim:
        bursts.append({"lane": lane, "ms": Time.get_ticks_msec(), "c": _feedback(r["hold"])})
    if Settings.particles:
        for i in 10:
            parts.append({"c": _feedback(r["hold"]), "x": (lane + 0.5) * size.x / 4.0, "y": size.y * 0.78, "vx": randf_range(-160, 160), "vy": randf_range(-300, -40), "life": 0.5})

## Hit / hold feedback colour from the level's own palette.
func _feedback(hold: bool) -> Color:
    return cur["fx_long"] if hold else cur["fx"]

## Releases are processed even while paused / finished so no pointer state can leak.
func _up(idx: int, cancelled: bool) -> void:
    var r := router.on_up(idx, Time.get_ticks_usec(), _now(), cancelled)
    if r["kind"] == "done":
        judge_time = 0.0

func _notification(what: int) -> void:
    if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
        pause()

# ---- frame ------------------------------------------------------------------------------------
func _miss_text(before: int) -> void:
    if j.n_miss != before:
        judge_text = I18n.t("game.miss")
        judge_time = 0.5

func _process(delta: float) -> void:
    if finished:
        if outro != "" and not results_shown and Time.get_ticks_msec() >= outro_end_ms:
            _show_results()
        if outro != "":
            hud.queue_redraw()
            queue_redraw()
        return
    if cd_end_ms > 0:
        if Time.get_ticks_msec() >= cd_end_ms:
            _begin_play()
        hud.queue_redraw()
        queue_redraw()
        return
    if paused:
        return
    var t := _now()
    var before := j.n_miss
    j.update(t)
    _miss_text(before)
    for i in 4:
        flash[i] = maxf(0.0, flash[i] - delta * 3.0)
    judge_time -= delta
    for p in parts:
        p["x"] += p["vx"] * delta
        p["y"] += p["vy"] * delta
        p["vy"] += 700.0 * delta
        p["life"] -= delta
    for i in range(parts.size() - 1, -1, -1):   # in place: no new array every frame
        if parts[i]["life"] <= 0.0:
            parts.remove_at(i)
    var res := flow.check(j, t, Music.ended)
    if res != LevelFlow.NONE:
        _begin_outro(res)
    _sync_stage(t, Music.playing)
    queue_redraw()

## Visual events follow the same clock as the notes, so they stay in sync through pause, seek and
## replay. They only change colours and draw on the stages - never notes or judging.
func _sync_stage(t: float, is_playing: bool) -> void:
    var act: Array = VisualEvents.active(events, t, stage_back.offset_s, spb, Music.duration()) if not events.is_empty() else []
    cur = VisualEvents.palette(sk, act)
    stage_back.base_color = cur["bg"]
    stage_back.show_time(act, t, is_playing)
    stage_front.show_time(act, t, is_playing)
    hud.queue_redraw()

func _draw() -> void:
    if cur.is_empty():
        return
    var w := size.x
    var h := size.y
    var lw := w / 4.0
    var hy := h * 0.78
    var th := h * 0.16
    var t := _now()
    var fx: Color = cur["fx"]
    var phase := float(Time.get_ticks_msec()) / 1000.0
    if _has_media():     # keep notes readable over pictures / video
        draw_rect(Rect2(0, 0, w, h), Color(cur["bg"].r, cur["bg"].g, cur["bg"].b, 0.18))
    var op := 0.0            # 0..1 progress of the end sequence
    if outro != "":
        op = 1.0 if results_shown else clampf(float(Time.get_ticks_msec() - outro_ms) / float(maxi(outro_end_ms - outro_ms, 1)), 0.0, 1.0)
    if outro == LevelFlow.DEFEAT and Settings.anim:
        draw_set_transform(Vector2(sin(float(Time.get_ticks_msec()) * 0.09) * 12.0 * (1.0 - op), op * op * 34.0))
    if Settings.beat_pulse and not paused:
        var bf := fposmod((t - float(level["offset"]) / 1000.0) / spb, 1.0)
        draw_rect(Rect2(0, 0, w, h), Color(fx.r, fx.g, fx.b, (1.0 - bf) * 0.14))
    for i in 4:
        if flash[i] > 0.0:
            draw_rect(Rect2(i * lw, 0, lw, h), Color(fx.r, fx.g, fx.b, flash[i] * 0.3))
        if i > 0:
            draw_rect(Rect2(i * lw - 1, 0, 2, h), cur["lane"])
    draw_rect(Rect2(0, hy - 3, w, 6), cur["line"])
    var beat_px := spb / ft * hy
    for i in range(j.lo, j.notes.size()):
        var n = j.notes[i]
        if n["t"] > t + ft + 0.05:
            break
        var s: int = n["s"]
        if s == Judge.HIT or s == Judge.DONE:
            continue
        var by: float = hy - (float(n["t"]) - t) / ft * hy
        var ty: float = by - th
        if n["l"]:
            ty = minf(hy - (float(n["e"]) - t) / ft * hy, by - th)
            if s == Judge.HOLDING or s == Judge.LIFTED:
                by = hy
        if by < 0.0 or ty > h or by - ty < 4.0:
            continue
        var rect := Rect2(n["k"] * lw + 4, ty, lw - 8, by - ty - 2)
        if n["l"]:
            var st := NoteArt.NORMAL
            if s == Judge.MISSED:
                st = NoteArt.MISSED
            elif s == Judge.HOLDING:
                st = NoteArt.ACTIVE
            elif s == Judge.LIFTED:
                st = NoteArt.INACTIVE
            NoteArt.draw_long(self, rect, th, long_style, cur, st, phase, beat_px, tap_style)
        else:
            NoteArt.draw_tap(self, rect, tap_style, cur, NoteArt.MISSED if s == Judge.MISSED else NoteArt.NORMAL)
    # hit animation: a ring that opens from the hit line
    var ms := Time.get_ticks_msec()
    for bi in range(bursts.size() - 1, -1, -1):
        var k := float(ms - int(bursts[bi]["ms"])) / 240.0
        if k >= 1.0:
            bursts.remove_at(bi)
            continue
        var ring := Rect2(bursts[bi]["lane"] * lw + 6, hy - th * 0.45, lw - 12, th * 0.6).grow(k * 18.0)
        var bc: Color = bursts[bi]["c"]
        var box := DUI.sb(Color(bc.r, bc.g, bc.b, 0.28 * (1.0 - k)), 20, 0.0)
        box.set_border_width_all(4)
        box.border_color = Color(bc.r, bc.g, bc.b, 0.9 * (1.0 - k))
        draw_style_box(box, ring)
    for p in parts:
        draw_rect(Rect2(p["x"], p["y"], 6, 6), Color(p["c"].r, p["c"].g, p["c"].b, clampf(p["life"] * 2.0, 0.0, 1.0)))
    draw_set_transform(Vector2.ZERO)

func _has_media() -> bool:
    for item in stage_back.act:
        var type: String = item["e"]["type"]
        if type == "bg" or type == "video":
            return true
    return false

## Score, energy, messages and end-of-run overlays sit above the level's own images and text.
func _draw_hud() -> void:
    if cur.is_empty():
        return
    var w := size.x
    var h := size.y
    var hy := h * 0.78
    var op := 0.0
    if outro != "":
        op = 1.0 if results_shown else clampf(float(Time.get_ticks_msec() - outro_ms) / float(maxi(outro_end_ms - outro_ms, 1)), 0.0, 1.0)
    var f := DUI.font("xbold")
    var top: float = app.top_inset + 12.0
    hud.draw_string_outline(f, Vector2(20, top + 34), str(j.score), HORIZONTAL_ALIGNMENT_LEFT, -1, 32, 8, cur["bg"])
    hud.draw_string(f, Vector2(20, top + 34), str(j.score), HORIZONTAL_ALIGNMENT_LEFT, -1, 32, cur["note"])
    if j.combo > 1:
        hud.draw_string_outline(f, Vector2(0, top + 76), "%dx" % j.combo, HORIZONTAL_ALIGNMENT_CENTER, w, 26, 8, cur["bg"])
        hud.draw_string(f, Vector2(0, top + 76), "%dx" % j.combo, HORIZONTAL_ALIGNMENT_CENTER, w, 26, cur["long"])
    if judge_time > 0.0:
        hud.draw_string_outline(f, Vector2(0, hy + 56), judge_text, HORIZONTAL_ALIGNMENT_CENTER, w, 28, 8, Color(cur["bg"].r, cur["bg"].g, cur["bg"].b, clampf(judge_time * 3.0, 0.0, 1.0)))
        hud.draw_string(f, Vector2(0, hy + 56), judge_text, HORIZONTAL_ALIGNMENT_CENTER, w, 28, Color(cur["note"].r, cur["note"].g, cur["note"].b, clampf(judge_time * 3.0, 0.0, 1.0)))
    if j.fail_enabled:
        _draw_lives(Vector2(16, top + 46))
    if outro == LevelFlow.DEFEAT:
        hud.draw_rect(Rect2(0, 0, w, h), Color(0.16, 0.02, 0.02, op * 0.74))
        if not results_shown:
            hud.draw_string(f, Vector2(0, h * 0.42), I18n.t("game.banner_lose"), HORIZONTAL_ALIGNMENT_CENTER, w, 38, Color(1.0, 0.86, 0.82, minf(op * 2.0, 1.0)))
    elif outro == LevelFlow.VICTORY and not results_shown:
        var grow := 1.0 - pow(1.0 - minf(op * 2.2, 1.0), 3.0)
        hud.draw_rect(Rect2(0, h * 0.42 - 48.0 * grow, w, 68.0 * grow), Color(cur["bg"].r, cur["bg"].g, cur["bg"].b, 0.92))
        hud.draw_string(f, Vector2(0, h * 0.42), I18n.t("game.banner_win"), HORIZONTAL_ALIGNMENT_CENTER, w, int(20.0 + 18.0 * grow), cur["note"])
    if cd_end_ms > 0:
        var left := maxi(cd_end_ms - Time.get_ticks_msec(), 0)
        var num := int(ceilf(float(left) / 500.0))
        hud.draw_rect(Rect2(0, 0, w, h), Color(cur["bg"].r, cur["bg"].g, cur["bg"].b, 0.45))
        hud.draw_string(f, Vector2(0, h * 0.42), str(num), HORIZONTAL_ALIGNMENT_CENTER, w, 120, cur["note"])

## Remaining lives: three hearts in a small rounded badge (neutral colours, so it sits well on any
## level palette). A lost heart stays as a dim outline; the badge blinks briefly when one is lost.
func _draw_lives(at: Vector2) -> void:
    var badge := DUI.sb(Color(0, 0, 0, 0.5), 18, 0.0)
    if j.lives < Judge.MAX_LIVES and judge_time > 0.25 and judge_text == I18n.t("game.miss"):
        badge.set_border_width_all(3)
        badge.border_color = Color.WHITE
    hud.draw_style_box(badge, Rect2(at.x, at.y, 112, 36))
    for i in Judge.MAX_LIVES:
        var c := at + Vector2(24 + i * 32, 18)
        var pts := PackedVector2Array()
        for q in range(25):
            var a := TAU * float(q) / 24.0
            var x := 16.0 * pow(sin(a), 3.0)
            var y := -(13.0 * cos(a) - 5.0 * cos(2.0 * a) - 2.0 * cos(3.0 * a) - cos(4.0 * a))
            pts.append(c + Vector2(x, y) * 0.68)
        if i < j.lives:
            pts.remove_at(pts.size() - 1)
            hud.draw_colored_polygon(pts, Color.WHITE)
        else:
            hud.draw_polyline(pts, Color(1, 1, 1, 0.45), 2.5, true)

# ---- results / pause --------------------------------------------------------------------------
## Victory: banner, confetti and applause while the music fades. Defeat: the song's pitch and volume
## sink while the field drops into a red shade. Then the matching results screen.
func _begin_outro(kind: String) -> void:
    if finished:
        return
    finished = true
    outro = kind
    reached = clampf(Music.time() / maxf(Music.duration(), 0.1), 0.0, 1.0)
    router.on_pause()
    pause_btn.visible = false
    outro_ms = Time.get_ticks_msec()
    if kind == LevelFlow.VICTORY:
        outro_end_ms = outro_ms + (1400 if Settings.anim else 400)
        Music.end_fade(1.3, 1.0)
        if Settings.result_sound:
            Music.play_sfx(VICTORY_SFX)
        if Settings.anim:
            fx_node = ResultFx.new()
            fx_node.colors = [cur["note"], cur["long"], cur["fx"], cur["line"], Color.WHITE]
            add_child(fx_node)
    else:
        outro_end_ms = outro_ms + (1900 if Settings.anim else 1200)
        Music.end_fade(1.8, 0.45)
    queue_redraw()

func _show_results() -> void:
    if results_shown:
        return
    results_shown = true
    var won := outro == LevelFlow.VICTORY
    var acc := j.accuracy()
    var grade := "C"
    if acc >= 0.95:
        grade = "S"
    elif acc >= 0.85:
        grade = "A"
    elif acc >= 0.7:
        grade = "B"
    var new_best := false
    if record and won:       # a lost run never replaces the best score
        var b = level.get("best", null)
        if b == null or j.score > int(b["score"]):
            level["best"] = {"score": j.score, "acc": acc}
            Store.save_level(level, false)
            new_best = true
    var c := VBoxContainer.new()
    c.add_theme_constant_override("separation", 8)
    var head := DUI.wrap(DUI.lbl(I18n.t("game.won") if won else I18n.t("game.lost"), 28))
    head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    c.add_child(head)
    var g := DUI.lbl(grade if won else "%d%%" % int(reached * 100.0), 72)
    g.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    c.add_child(g)
    if not won:
        var sub := DUI.wrap(DUI.dim(I18n.t("game.reached"), 14))
        sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        c.add_child(sub)
    var sc := DUI.lbl(I18n.t("game.pts", [j.score]), 26)
    sc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    c.add_child(sc)
    if new_best:
        var nb := DUI.lbl(I18n.t("game.new_best"), 16)
        nb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        c.add_child(nb)
    var st := DUI.wrap(DUI.lbl(I18n.t("game.stats", [int(acc * 100.0), j.max_combo, j.n_perf, j.n_good, j.n_miss]), 16))
    st.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    c.add_child(st)
    _buttons(c, I18n.t("game.back"), I18n.t("game.retry"))
    if fx_node != null and is_instance_valid(fx_node):
        move_child(fx_node, get_child_count() - 1)   # confetti keeps falling over the results

func pause() -> void:
    if paused or finished:
        return
    paused = true
    cd_end_ms = 0
    Music.pause()
    router.on_pause()
    _sync_stage(_now(), false)
    var c := VBoxContainer.new()
    c.add_theme_constant_override("separation", 10)
    var t := DUI.lbl(I18n.t("game.paused"), 28)
    t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    c.add_child(t)
    var r := DUI.btn(I18n.t("game.resume"), "lime", 60)
    r.pressed.connect(DUI.debounced(_resume))
    c.add_child(r)
    _buttons(c, I18n.t("game.quit"), I18n.t("game.retry"))
    queue_redraw()

func _buttons(c: VBoxContainer, left: String, right: String) -> void:
    var row := HBoxContainer.new()
    row.add_theme_constant_override("separation", 8)
    var a := DUI.btn(left, "chip", 56)
    a.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    var b := DUI.btn(right, "dark", 56)
    b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    a.pressed.connect(DUI.debounced(_quit))
    b.pressed.connect(DUI.debounced(_retry))
    row.add_child(a)
    row.add_child(b)
    c.add_child(row)
    layer = DUI.modal(self, c)

## Resume does NOT rewind the song: the notes stay exactly where they were, a short countdown
## runs with the state frozen, then the music continues from the very position it was paused at.
## (The old resume restarted the audio 1.5 s earlier while keeping judged notes judged, which made
## hit notes vanish and missed ones reappear: the visible "rollback".)
func _resume() -> void:
    if layer == null or cd_end_ms > 0 or not paused:
        return
    layer.queue_free()
    layer = null
    cd_end_ms = Time.get_ticks_msec() + COUNTDOWN_MS

func _begin_play() -> void:
    cd_end_ms = 0
    paused = false
    flow.resume()
    var at := Music.paused_pos()
    j.resume_grace(at - float(Settings.latency_ms) / 1000.0)
    Music.play(at)

func _retry() -> void:
    start(level, from_t, record, on_exit)

func _quit() -> void:
    if closing:
        return
    closing = true
    router.on_pause()
    Music.stop()
    Music.stop_sfx()
    on_exit.call()

func on_back() -> void:
    if finished:
        if results_shown:
            _quit()
        else:
            outro_end_ms = 0     # back during the end sequence skips straight to the results
    else:
        pause()
