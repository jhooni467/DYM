class_name StageView
extends Control
## Draws a level's visual events for one song time. The game and the editor preview use two of
## these: `back` (background colour, backgrounds, video, images behind the notes) and front (effects,
## images and text above the notes). It never takes input and never changes notes or timing.

const SILENT_BUS := "DYM_Silent"
const MAX_CACHED := 12

var back := true
var base_color := Color(0, 0, 0, 0)
var act: Array = []
var t := 0.0
var offset_s := 0.0
var spb := 0.5
var playing := false
var tex_cache := {}
var _clip: Control = null
var _player: VideoStreamPlayer = null
var _video_key := ""
var _frames := {}     # frames folder -> {meta, tex, index}

func _init() -> void:
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    clip_contents = true

## Loads the images up front (up to MAX_CACHED) so showing one mid-song does not stall a frame.
func preload_assets(events: Array) -> void:
    for e in events:
        var p := str(e.get("asset", ""))
        if p != "" and not p.ends_with(".ogv") and not p.ends_with(".frames") and tex_cache.size() < MAX_CACHED:
            texture(p)

func texture(path: String) -> Texture2D:
    if tex_cache.has(path):
        return tex_cache[path]
    if not FileAccess.file_exists(path):
        return null
    var img := Image.load_from_file(path)
    if img == null or img.is_empty():
        return null
    if tex_cache.size() >= MAX_CACHED:
        tex_cache.erase(tex_cache.keys()[0])
    var tx := ImageTexture.create_from_image(img)
    tex_cache[path] = tx
    return tx

func show_time(active_items: Array, time_s: float, is_playing: bool) -> void:
    act = active_items
    t = time_s
    playing = is_playing
    _sync_video()
    queue_redraw()

## Frame of an MP4 / GIF frame sequence at media time `mt`. One texture per folder, reloaded only
## when the frame changes.
func frame_texture(dir: String, mt: float, loop: bool) -> Texture2D:
    var fr: Dictionary = _frames.get(dir, {})
    if fr.is_empty():
        var meta = JSON.parse_string(FileAccess.get_file_as_string(dir + "/meta.json"))
        if typeof(meta) != TYPE_DICTIONARY:
            return null
        fr = {"meta": meta, "tex": null, "index": -1}
        _frames[dir] = fr
    var meta_d: Dictionary = fr["meta"]
    var i := MediaProbe.frame_index(meta_d["times"], float(meta_d["length"]), mt, loop)
    if i < 0:
        return null
    if i != int(fr["index"]):
        var img := Image.load_from_file("%s/%05d.%s" % [dir, i, str(meta_d["ext"])])
        if img == null or img.is_empty():
            return fr["tex"]
        var old: ImageTexture = fr["tex"]
        if old != null and Vector2i(old.get_size()) == img.get_size() and old.get_format() == img.get_format():
            old.update(img)
        else:
            fr["tex"] = ImageTexture.create_from_image(img)
        fr["index"] = i
    return fr["tex"]

# ---- video -----------------------------------------------------------------------------------
static func _silent_bus() -> String:
    if AudioServer.get_bus_index(SILENT_BUS) < 0:
        var i := AudioServer.bus_count
        AudioServer.add_bus(i)
        AudioServer.set_bus_name(i, SILENT_BUS)
        AudioServer.set_bus_mute(i, true)
    return SILENT_BUS

func _drop_video() -> void:
    if _clip != null:
        _clip.queue_free()
    _clip = null
    _player = null
    _video_key = ""

## OGV is played by Godot's player (one at a time, the top-most one on this side of the notes). It
## is always muted: muted bus and -80 dB, so it cannot disturb the song. MP4 and GIF are frame
## sequences drawn in _draw().
func _sync_video() -> void:
    var item: Dictionary = {}
    for it in act:
        var ev: Dictionary = it["e"]
        if (ev["type"] == "video" or ev["type"] == "bg") and str(ev.get("asset", "")).ends_with(".ogv"):
            var above: bool = ev["type"] == "video" and bool(ev["front"])
            if above != back:
                item = it
    if item.is_empty():
        _drop_video()
        return
    var e: Dictionary = item["e"]
    var path := str(e["asset"])
    var key := "%d|%s" % [int(e["id"]), path]
    var age: float = float(item["age"]) + float(e["in"])
    var looping: bool = e.get("loop", true)
    if key != _video_key:
        _drop_video()
        if not FileAccess.file_exists(path):
            return
        _clip = Control.new()
        _clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
        _clip.clip_contents = true
        add_child(_clip)
        _clip.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
        _player = VideoStreamPlayer.new()
        _player.mouse_filter = Control.MOUSE_FILTER_IGNORE
        _player.expand = true
        _player.bus = _silent_bus()
        _player.volume_db = -80.0
        var stream := VideoStreamTheora.new()
        stream.file = path
        _player.stream = stream
        _clip.add_child(_player)
        var pl := _player
        _player.finished.connect(func():
            if looping and is_instance_valid(pl):
                pl.play())
        _player.play()
        if age > 0.3:
            _player.stream_position = age
        _video_key = key
    var vs := Vector2(16, 9)
    var vt := _player.get_video_texture()
    if vt != null and vt.get_size().x > 0:
        vs = vt.get_size()
    var r := media_rect(vs, e)
    _player.position = r.position
    _player.size = r.size
    _player.pivot_offset = r.size * 0.5
    _player.rotation = deg_to_rad(float(e.get("rot", 0.0))) if e["type"] == "video" else 0.0
    _player.modulate.a = float(item["a"])
    if not playing and not looping and absf(_player.stream_position - age) > 0.25:
        _player.stream_position = age      # scrubbing (needs a Godot version with Theora seeking)
    _player.paused = not playing

## Backdrops (and old full-screen videos) cover / fit the screen; overlays are placed by their
## centre (x, y as screen fractions) with a width of `scale` screens.
func media_rect(src: Vector2, e: Dictionary) -> Rect2:
    if e["type"] == "bg" or bool(e.get("cover", false)):
        var full := e.duplicate()
        if e["type"] != "bg":
            full["x"] = 0.0
            full["y"] = 0.0
        return fit_rect(src, full)
    var wdt: float = float(e["scale"]) * size.x
    var d := Vector2(wdt, wdt * src.y / maxf(src.x, 1.0))
    return Rect2(Vector2(float(e["x"]) * size.x, float(e["y"]) * size.y) - d * 0.5, d)

## Where a picture / video of size `src` goes: cover or contain the screen, then scale and offset.
func fit_rect(src: Vector2, e: Dictionary) -> Rect2:
    var sx := size.x / maxf(src.x, 1.0)
    var sy := size.y / maxf(src.y, 1.0)
    var k := maxf(sx, sy) if str(e.get("fit", "cover")) == "cover" else minf(sx, sy)
    var d: Vector2 = src * k * float(e["scale"])
    return Rect2((size - d) * 0.5 + Vector2(float(e["x"]) * size.x, float(e["y"]) * size.y), d)

# ---- drawing ---------------------------------------------------------------------------------
func _draw() -> void:
    if back and base_color.a > 0.0:
        draw_rect(Rect2(Vector2.ZERO, size), base_color)
    for item in act:
        var e: Dictionary = item["e"]
        var type: String = e["type"]
        var a: float = item["a"]
        if type == "image" or type == "video" or type == "gif":
            if bool(e["front"]) != back:
                _draw_overlay(item)
        elif back:
            if type == "bg":
                _draw_bg(item)
        elif type == "effect":
            _draw_effect(item)
        elif type == "text":
            _draw_text(item)

func _gradient(top: Color, bottom: Color, a: float) -> void:
    var pts := PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0), size, Vector2(0, size.y)])
    var t0 := Color(top.r, top.g, top.b, a)
    var t1 := Color(bottom.r, bottom.g, bottom.b, a)
    draw_polygon(pts, PackedColorArray([t0, t0, t1, t1]))

func _draw_bg(item: Dictionary) -> void:
    var e: Dictionary = item["e"]
    var a: float = item["a"]
    var path := str(e["asset"])
    if path != "":
        if path.ends_with(".ogv"):
            return                  # drawn by the video player
        var tx: Texture2D = frame_texture(path, float(item["age"]) + float(e["in"]), true) if path.ends_with(".frames") else texture(path)
        if tx != null:
            draw_texture_rect(tx, fit_rect(tx.get_size(), e), false, Color(1, 1, 1, a))
        return
    var p: String = e["preset"]
    var w := size.x
    var h := size.y
    var id: int = e["id"]
    var tone := Color(str(e["color"]))
    if p == "solid":
        draw_rect(Rect2(0, 0, w, h), Color(tone.r, tone.g, tone.b, a))
    elif p == "dusk":
        _gradient(Color("2a1b4a"), Color("e0704a"), a)
        draw_circle(Vector2(w * 0.5, h * 0.62), w * 0.22, Color(1.0, 0.82, 0.45, a * 0.7))
    elif p == "neon":
        _gradient(Color("070a12"), Color("1a1040"), a)
        var scroll := fposmod((t - offset_s) / spb, 1.0)
        for i in 9:
            var k := (float(i) + scroll) / 9.0
            var y := h * 0.35 + h * 0.65 * k * k
            draw_line(Vector2(0, y), Vector2(w, y), Color(0.95, 0.25, 0.8, a * (0.15 + 0.5 * k)), 2.0 + 3.0 * k, true)
        for i in range(-4, 5):
            draw_line(Vector2(w * 0.5 + i * w * 0.03, h * 0.35), Vector2(w * 0.5 + i * w * 0.28, h), Color(0.2, 0.85, 1.0, a * 0.35), 2.0, true)
    elif p == "grid":
        _gradient(tone.darkened(0.45), tone, a)
        var off := fposmod(t * 30.0, 48.0)
        var gy := off
        while gy < h:
            draw_line(Vector2(0, gy), Vector2(w, gy), Color(tone.lightened(0.6).r, tone.lightened(0.6).g, tone.lightened(0.6).b, a * 0.28), 2.0)
            gy += 48.0
        var gx := 0.0
        while gx <= w:
            draw_line(Vector2(gx, 0), Vector2(gx, h), Color(tone.lightened(0.6).r, tone.lightened(0.6).g, tone.lightened(0.6).b, a * 0.2), 2.0)
            gx += 48.0
    elif p == "aurora":
        _gradient(Color("04101c"), Color("0a2a2c"), a)
        var cols := [Color("35e0a1"), Color("6a5cff"), Color("2fb8ff")]
        for i in 3:
            var c := Vector2(w * (0.5 + 0.38 * sin(t * 0.23 + i * 2.1)), h * (0.3 + 0.16 * i + 0.05 * cos(t * 0.31 + i)))
            var col: Color = cols[i]
            for r in 5:
                draw_circle(c, w * (0.45 - r * 0.07), Color(col.r, col.g, col.b, a * 0.05))
    elif p == "stripes":
        _gradient(tone.darkened(0.3), tone.lightened(0.12), a)
        var sx := fposmod(t * 40.0, 90.0) - h
        while sx < w:
            draw_colored_polygon(PackedVector2Array([Vector2(sx, h), Vector2(sx + 40, h), Vector2(sx + h + 40, 0), Vector2(sx + h, 0)]), Color(tone.lightened(0.6).r, tone.lightened(0.6).g, tone.lightened(0.6).b, a * 0.16))
            sx += 90.0
    else:
        _gradient(Color("03040c"), Color("10142e"), a)
        for i in 60:
            var pos := Vector2(VisualEvents.noise(id, i) * w, VisualEvents.noise(id, i + 99) * h)
            var tw := 0.45 + 0.55 * absf(sin(t * (0.6 + VisualEvents.noise(id, i + 7)) + i))
            draw_circle(pos, 1.0 + 2.0 * VisualEvents.noise(id, i + 3), Color(1, 1, 1, a * tw))

func _draw_effect(item: Dictionary) -> void:
    var e: Dictionary = item["e"]
    var a: float = item["a"]
    var age: float = item["age"]
    var k: float = clampf(float(e["intensity"]), 0.0, 1.0)
    var col := Color(str(e["color"]))
    var w := size.x
    var h := size.y
    var id: int = e["id"]
    var kind: String = e["kind"]
    if kind == "particles":
        var n := 8 + int(36.0 * k)
        for i in n:
            var x := VisualEvents.noise(id, i) * w
            var speed := 50.0 + VisualEvents.noise(id, i + 101) * 140.0
            var y := h - fposmod(age * speed + VisualEvents.noise(id, i + 211) * h, h)
            x += sin(age * 1.7 + i) * 10.0
            draw_circle(Vector2(x, y), 2.0 + VisualEvents.noise(id, i + 37) * 5.0, Color(col.r, col.g, col.b, a * 0.8))
    elif kind == "glow":
        var hy := h * 0.78
        for i in 7:
            var half := 12.0 + i * 16.0
            draw_rect(Rect2(0, hy - half, w, half * 2.0), Color(col.r, col.g, col.b, a * k * 0.07))
    elif kind == "pulse":
        var ph := fposmod((t - offset_s) / spb, 1.0)
        var al := (1.0 - ph) * a * (0.25 + 0.5 * k)
        var th := 8.0 + 22.0 * k
        for i in 3:
            var m := th * float(i + 1) / 3.0
            draw_rect(Rect2(m * 0.5, m * 0.5, w - m, h - m), Color(col.r, col.g, col.b, al * 0.45), false, m)
    elif kind == "flash":
        # capped brightness and a soft decay: full-screen strobing is uncomfortable / unsafe
        var fade := clampf(1.0 - age / 0.6, 0.0, 1.0)
        draw_rect(Rect2(0, 0, w, h), Color(col.r, col.g, col.b, 0.55 * k * fade * clampf(float(e["alpha"]), 0.0, 1.0)))
    elif kind == "wipe":
        var p: float = age / maxf(age + float(item["left"]), 0.01)
        var x := -w * 0.7 + p * w * 2.1
        var band := w * (0.2 + 0.4 * k)
        draw_colored_polygon(PackedVector2Array([Vector2(x, 0), Vector2(x + band, 0), Vector2(x + band - w * 0.3, h), Vector2(x - w * 0.3, h)]), Color(col.r, col.g, col.b, a * 0.75))

## Image, GIF or MP4 overlay (OGV overlays are drawn by the video player).
func _draw_overlay(item: Dictionary) -> void:
    var e: Dictionary = item["e"]
    var path := str(e["asset"])
    if path == "" or path.ends_with(".ogv"):
        return
    var tx: Texture2D = frame_texture(path, float(item["age"]) + float(e["in"]), bool(e.get("loop", true))) if path.ends_with(".frames") else texture(path)
    if tx == null:
        return
    var r := media_rect(tx.get_size(), e)
    draw_set_transform(r.get_center(), deg_to_rad(float(e.get("rot", 0.0))), Vector2.ONE)
    draw_texture_rect(tx, Rect2(-r.size * 0.5, r.size), false, Color(1, 1, 1, float(item["a"])))
    draw_set_transform(Vector2.ZERO)

static var _system_fonts := {}

static func text_font(id: String) -> Font:
    if id == "xbold" or id == "bold" or id == "regular":
        return DUI.font(id)
    if not _system_fonts.has(id):
        var sf := SystemFont.new()
        sf.font_names = PackedStringArray(["serif"] if id == "serif" else ["monospace"])
        sf.font_weight = 700
        _system_fonts[id] = sf
    return _system_fonts[id]

## Id of the front-most text / picture / video element under `p` (0 = none), for tapping in the preview.
func hit(p: Vector2) -> int:
    for i in range(act.size() - 1, -1, -1):
        var e: Dictionary = act[i]["e"]
        var type: String = e["type"]
        if (type == "image" or type == "video" or type == "gif") and bool(e["front"]) != back:
            var tx: Texture2D = null
            var path := str(e["asset"])
            if path.ends_with(".frames"):
                tx = frame_texture(path, float(act[i]["age"]) + float(e["in"]), true)
            elif not path.ends_with(".ogv"):
                tx = texture(path)
            var src := tx.get_size() if tx != null else Vector2(16, 9)
            if media_rect(src, e).grow(8.0).has_point(p):
                return int(e["id"])
        elif type == "text" and not back:
            var fs := maxi(int(float(e["size"]) * size.x / 420.0), 8)
            var dim := text_font(str(e.get("font", "xbold"))).get_multiline_string_size(str(e["text"]), HORIZONTAL_ALIGNMENT_LEFT, size.x, fs)
            var at := Vector2(float(e["x"]) * size.x, float(e["y"]) * size.y)
            var left := at.x - dim.x * 0.5
            if str(e["align"]) == "left":
                left = at.x
            elif str(e["align"]) == "right":
                left = at.x - dim.x
            if Rect2(left, at.y - fs, dim.x, dim.y).grow(10.0).has_point(p):
                return int(e["id"])
    return 0

func _draw_text(item: Dictionary) -> void:
    var e: Dictionary = item["e"]
    var text: String = e["text"]
    if text == "":
        return
    var anim := VisualEvents.text_anim(e, float(item["age"]), float(item["left"]))
    var a: float = clampf(float(anim["a"]), 0.0, 1.0) * float(item["a"])
    var col := Color(str(e["color"]))
    col.a = a
    var f := text_font(str(e.get("font", "xbold")))
    var fs := maxi(int(float(e["size"]) * size.x / 420.0), 8)
    var align := HORIZONTAL_ALIGNMENT_CENTER
    var width := size.x
    var off := -width * 0.5
    if str(e["align"]) == "left":
        align = HORIZONTAL_ALIGNMENT_LEFT
        off = 0.0
    elif str(e["align"]) == "right":
        align = HORIZONTAL_ALIGNMENT_RIGHT
        off = -width
    var sc: float = anim["scale"]
    draw_set_transform(Vector2(float(e["x"]) * size.x, float(e["y"]) * size.y + float(anim["dy"])), 0.0, Vector2(sc, sc))
    if bool(e.get("outline", true)):
        var edge := Color(0, 0, 0, 0.65 * a) if col.get_luminance() > 0.35 else Color(1, 1, 1, 0.65 * a)
        draw_multiline_string_outline(f, Vector2(off, 0), text, align, width, fs, -1, maxi(int(fs * 0.22), 4), edge)
    draw_multiline_string(f, Vector2(off, 0), text, align, width, fs, -1, col)
    draw_set_transform(Vector2.ZERO)
