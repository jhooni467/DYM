class_name NoteArt
extends RefCounted
## One design system for every note. DRAW ONLY: every function paints inside the Rect2 it is given,
## so a design can never change hitboxes, timing, duration or scoring.
##
## Shared language: a darker depth edge below the face, a gloss bar, a thin contrast rim, and a soft
## glow while held. A long note's head is the SAME shape as the chosen tap design, on top of a body
## whose pattern is the long design.
## States: NORMAL, ACTIVE (held: bright + glow + moving shine), INACTIVE (released early: grey and
## hollow, waiting for a re-press), MISSED (red-tinted and faded).

const NORMAL := 0
const ACTIVE := 1
const INACTIVE := 2
const MISSED := 3
const DEPTH := 5.0

const TAP_STYLES := ["block", "pill", "outline", "bevel", "chevron"]
const LONG_STYLES := ["solid", "capsule", "rail", "segments", "ribbon", "stripes"]

static var _sb: StyleBoxFlat = null

static func tap_style(id: String) -> String:
    return id if TAP_STYLES.has(id) else "block"

static func long_style(id: String) -> String:
    return id if LONG_STYLES.has(id) else "solid"

static func _round(ci: CanvasItem, r: Rect2, fill: Color, radius: float, line: int, line_col: Color, glow: float = 0.0, glow_col: Color = Color(0, 0, 0, 0)) -> void:
    if r.size.x < 1.0 or r.size.y < 1.0:
        return
    if _sb == null:
        _sb = StyleBoxFlat.new()
        _sb.anti_aliasing = true
    _sb.bg_color = fill
    _sb.set_corner_radius_all(int(maxf(minf(radius, minf(r.size.x, r.size.y) * 0.5), 0.0)))
    _sb.set_border_width_all(line)
    _sb.border_color = line_col
    _sb.shadow_size = int(glow)
    _sb.shadow_color = glow_col
    ci.draw_style_box(_sb, r)

## Corners of a polygon rounded with short curves; consecutive duplicate points are dropped because
## Godot cannot triangulate them.
static func _round_poly(pts: Array, rad: float) -> Array:
    var out: Array = []
    var n: int = pts.size()
    for i in range(n):
        var p: Vector2 = pts[i]
        var a: Vector2 = pts[(i + n - 1) % n]
        var b: Vector2 = pts[(i + 1) % n]
        var s: Vector2 = p.lerp(a, minf(rad / maxf(p.distance_to(a), 0.001), 0.45))
        var e: Vector2 = p.lerp(b, minf(rad / maxf(p.distance_to(b), 0.001), 0.45))
        for k in range(5):
            var t := float(k) / 4.0
            var q: Vector2 = s.lerp(p, t).lerp(p.lerp(e, t), t)
            if out.is_empty() or q.distance_to(out.back()) > 0.6:
                out.append(q)
    if out.size() > 1 and out.front().distance_to(out.back()) <= 0.6:
        out.pop_back()
    return out

static func _poly(ci: CanvasItem, pts: Array, fill: Color, rim: Color, rim_w: float) -> void:
    if pts.size() < 3:
        return
    var arr := PackedVector2Array()
    for q in pts:
        arr.append(q)
    ci.draw_colored_polygon(arr, fill)
    arr.append(pts[0])
    ci.draw_polyline(arr, rim, rim_w, true)

static func _outline_of(r: Rect2, style: String) -> Array:
    var x: float = r.position.x
    var y: float = r.position.y
    var w: float = r.size.x
    var h: float = r.size.y
    if style == "bevel":
        var c: float = minf(minf(w, h) * 0.34, 18.0)
        return _round_poly([Vector2(x + c, y), Vector2(x + w - c, y), Vector2(x + w, y + c), Vector2(x + w, y + h - c), Vector2(x + w - c, y + h), Vector2(x + c, y + h), Vector2(x, y + h - c), Vector2(x, y + c)], 5.0)
    return _round_poly([Vector2(x, y), Vector2(x + w, y), Vector2(x + w, y + h * 0.62), Vector2(x + w * 0.5, y + h), Vector2(x, y + h * 0.62)], 10.0)

## Rim colour that keeps a face readable on its own and on the background.
static func _rim(face: Color) -> Color:
    if face.get_luminance() < 0.35:
        return Color(1, 1, 1, 0.5 * face.a)
    return Color(0, 0, 0, 0.38 * face.a)

static func _tint(c: Color, state: int) -> Color:
    if state == MISSED:       # the note's own colour, drained and faded (no foreign accent)
        var l: float = c.get_luminance()
        var m: Color = c.lerp(Color(l, l, l), 0.55)
        return Color(m.r, m.g, m.b, 0.34)
    if state == INACTIVE:
        var lum: float = c.get_luminance()
        var g: Color = c.lerp(Color(lum, lum, lum), 0.75)
        return Color(g.r, g.g, g.b, 0.6)
    return c

## The solid "key cap" used by tap notes and long-note heads.
static func _cap(ci: CanvasItem, r: Rect2, style: String, face: Color, glow_col: Color, glow: float) -> void:
    var st := tap_style(style)
    var x: float = r.position.x
    var w: float = r.size.x
    var depth: float = minf(DEPTH, r.size.y * 0.2)
    var top := Rect2(x, r.position.y, w, r.size.y - depth)
    var low := Rect2(x, r.position.y + depth, w, r.size.y - depth)
    var side: Color = face.darkened(0.42)
    var rim: Color = _rim(face)
    var rad := 16.0
    if st == "pill":
        rad = r.size.y * 0.5
    if st == "bevel" or st == "chevron":
        if glow > 0.0:
            var halo := _outline_of(top.grow(5.0), st)
            _poly(ci, halo, Color(glow_col.r, glow_col.g, glow_col.b, 0.3), Color(glow_col.r, glow_col.g, glow_col.b, 0.15), 6.0)
        _poly(ci, _outline_of(low, st), side, side, 1.0)
        _poly(ci, _outline_of(top, st), face, rim, 2.0)
        if st == "bevel":
            _poly(ci, _outline_of(top.grow(-minf(9.0, top.size.y * 0.22)), st), face.lightened(0.16), face.lightened(0.3), 1.0)
        else:
            var mark := PackedVector2Array()
            mark.append(Vector2(x + w * 0.3, top.position.y + top.size.y * 0.3))
            mark.append(Vector2(x + w * 0.5, top.position.y + top.size.y * 0.55))
            mark.append(Vector2(x + w * 0.7, top.position.y + top.size.y * 0.3))
            ci.draw_polyline(mark, _rim(face), 5.0, true)
    elif st == "outline":
        _round(ci, low, Color(0, 0, 0, 0), rad, 6, side)
        _round(ci, top, Color(face.r, face.g, face.b, face.a * 0.22), rad, 7, face, glow, glow_col)
        var bar := Rect2(x + w * 0.3, top.position.y + top.size.y * 0.42, w * 0.4, maxf(top.size.y * 0.16, 4.0))
        _round(ci, bar, face, bar.size.y * 0.5, 0, face)
    else:
        _round(ci, low, side, rad, 0, side, glow, glow_col)
        _round(ci, top, face, rad, 2, rim)
    if st != "outline" and r.size.y >= 20.0:
        var gloss := Rect2(x + w * 0.17, top.position.y + top.size.y * 0.13, w * 0.66, maxf(top.size.y * 0.13, 3.0))
        _round(ci, gloss, Color(1, 1, 1, 0.24 * face.a), gloss.size.y * 0.5, 0, face)

static func draw_tap(ci: CanvasItem, r: Rect2, style: String, pal: Dictionary, state: int) -> void:
    var face: Color = _tint(pal["note"], state)
    var glow := 0.0
    if state == ACTIVE:
        face = face.lerp(pal["fx"], 0.45).lightened(0.18)
        glow = 10.0
    var fx: Color = pal["fx"]
    _cap(ci, r, style, face, Color(fx.r, fx.g, fx.b, 0.55), glow)

## r = the whole note (tail at the top, head at the bottom). head_h = height of the head cap,
## beat_px = pixels per beat (segment marks), phase = seconds (held animation).
static func draw_long(ci: CanvasItem, r: Rect2, head_h: float, style: String, pal: Dictionary, state: int, phase: float, beat_px: float, head_style: String = "block") -> void:
    var st := long_style(style)
    var fx: Color = pal.get("fx_long", pal["fx"])
    var base: Color = pal["long"]
    var face: Color = base
    var head_face: Color = base.lightened(0.14)
    var glow := 0.0
    var glow_col := Color(fx.r, fx.g, fx.b, 0.5)
    if state == ACTIVE:
        face = base.lerp(fx, 0.5).lightened(0.2)
        head_face = base.lerp(fx, 0.75).lightened(0.3)
        glow = 8.0 + 4.0 * sin(phase * 9.0)
    face = _tint(face, state)
    head_face = _tint(head_face, state)
    var x: float = r.position.x
    var y: float = r.position.y
    var w: float = r.size.x
    var hh: float = minf(head_h, r.size.y)
    var bw: float = w * (0.52 if st == "ribbon" else 0.74)
    var bx: float = x + (w - bw) * 0.5
    var bottom: float = y + r.size.y - hh * 0.5
    var body := Rect2(bx, y, bw, maxf(bottom - y, 1.0))
    var rad: float = bw * 0.5 if st == "capsule" else 14.0
    var light: Color = face.lightened(0.28)
    var shade: Color = face.darkened(0.3)
    var mark_col: Color = _rim(face)
    if state == INACTIVE:
        _round(ci, body, Color(face.r, face.g, face.b, 0.2), rad, 4, face)
    elif st == "rail":
        _round(ci, body, Color(face.r, face.g, face.b, face.a * 0.3), rad, 6, face, glow, glow_col)
        _round(ci, Rect2(x + w * 0.5 - 6.0, y + 12.0, 12.0, maxf(body.size.y - 12.0, 1.0)), face, 6.0, 0, face)
    else:
        _round(ci, body, face, rad, 2, _rim(face), glow, glow_col)
    var top_y: float = y + 18.0
    if state != INACTIVE:
        if st == "solid":
            _round(ci, Rect2(bx + bw * 0.18, top_y, bw * 0.16, maxf(bottom - top_y - hh * 0.5, 1.0)), Color(light.r, light.g, light.b, 0.6 * face.a), 6.0, 0, light)
        elif st == "capsule":
            _round(ci, Rect2(bx + 6.0, y + rad * 0.6, 5.0, maxf(body.size.y - rad * 1.2, 1.0)), light, 3.0, 0, light)
            _round(ci, Rect2(bx + bw - 11.0, y + rad * 0.6, 5.0, maxf(body.size.y - rad * 1.2, 1.0)), shade, 3.0, 0, shade)
        elif st == "segments" and beat_px >= 14.0:
            var yy: float = bottom - hh * 0.5 - beat_px * 0.5
            var n := 0
            while yy > top_y and n < 60:
                _round(ci, Rect2(bx + 7.0, yy, bw - 14.0, 6.0), mark_col, 3.0, 0, mark_col)
                yy -= beat_px * 0.5
                n += 1
        elif st == "ribbon":
            _round(ci, Rect2(x + 2.0, y + 8.0, 6.0, maxf(bottom - y - 8.0, 1.0)), face, 3.0, 0, face)
            _round(ci, Rect2(x + w - 8.0, y + 8.0, 6.0, maxf(bottom - y - 8.0, 1.0)), face, 3.0, 0, face)
        elif st == "stripes":
            var off: float = fposmod(phase * 36.0, 22.0) if state == ACTIVE else 0.0
            var sy: float = bottom - hh * 0.5 - 14.0 - off
            var k := 0
            while sy > top_y and k < 90:
                _round(ci, Rect2(bx + 8.0, sy, bw - 16.0, 9.0), Color(light.r, light.g, light.b, 0.75 * face.a), 5.0, 0, light)
                sy -= 22.0
                k += 1
        if state == ACTIVE:
            var run: float = maxf(bottom - y - 34.0, 1.0)
            var shine_y: float = bottom - 26.0 - fposmod(phase * 1.3, 1.0) * run
            if shine_y > y + 4.0:
                _round(ci, Rect2(bx + 4.0, shine_y, bw - 8.0, 16.0), Color(1, 1, 1, 0.3), 8.0, 0, light)
    # tail: a rounded end bar marks exactly where the hold finishes
    var tail := Rect2(x + w * 0.1, y, w * 0.8, minf(12.0, r.size.y * 0.25))
    _round(ci, tail, head_face, tail.size.y * 0.5, 2, _rim(head_face))
    _cap(ci, Rect2(x, y + r.size.y - hh, w, hh), head_style, head_face, glow_col, glow)
