"""Rasterises the real DIcon / NoteArt drawing code (transpiled) with PIL. This is an APPROXIMATE
software render for design review - it is NOT a Godot screenshot (anti-aliasing, StyleBoxFlat
borders and line joins differ slightly)."""
import math, os, sys
from PIL import Image, ImageDraw, ImageFont
from loadgd import load, ROOT
ns = load("DIcon", "NoteArt")
V2, R2, C = ns["Vector2"], ns["Rect2"], ns["Color"]
SS = 4

def rgba(c): return (int(c.r * 255), int(c.g * 255), int(c.b * 255), int(max(0, min(1, c.a)) * 255))

def paint(ctrl, w, h, bg):
    img = Image.new("RGBA", (w * SS, h * SS), rgba(bg))
    for op in ctrl.ops:
        layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
        d = ImageDraw.Draw(layer)
        k = op[0]
        P = lambda v: (v.x * SS, v.y * SS)
        if k == "line":
            d.line([P(op[1]), P(op[2])], fill=rgba(op[3]), width=max(1, int(op[4] * SS)))
            for v in (op[1], op[2]):
                r = op[4] * SS / 2; d.ellipse([v.x*SS - r, v.y*SS - r, v.x*SS + r, v.y*SS + r], fill=rgba(op[3]))
        elif k == "rect":
            r = op[1]; x0, y0 = r.position.x * SS, r.position.y * SS; x1, y1 = x0 + r.size.x * SS, y0 + r.size.y * SS
            if op[3]: d.rectangle([x0, y0, x1, y1], fill=rgba(op[2]))
            else: d.rectangle([x0, y0, x1, y1], outline=rgba(op[2]), width=max(1, int(op[4] * SS)))
        elif k == "circle":
            p, r = op[1], op[2] * SS; d.ellipse([p.x*SS - r, p.y*SS - r, p.x*SS + r, p.y*SS + r], fill=rgba(op[3]))
        elif k == "arc":
            p, r, a0, a1 = op[1], op[2] * SS, op[3], op[4]
            wd = max(1, int(op[6] * SS))
            if a1 - a0 >= math.tau - 1e-6:
                d.ellipse([p.x*SS - r, p.y*SS - r, p.x*SS + r, p.y*SS + r], outline=rgba(op[5]), width=wd)
            else:
                d.arc([p.x*SS - r, p.y*SS - r, p.x*SS + r, p.y*SS + r], math.degrees(a0), math.degrees(a1), fill=rgba(op[5]), width=wd)
        elif k == "poly":
            d.polygon([P(v) for v in op[1]], fill=rgba(op[2]))
        elif k == "polyline":
            pts = [P(v) for v in op[1]]
            d.line(pts, fill=rgba(op[2]), width=max(1, int(op[3] * SS)), joint="curve")
        elif k == "sb":
            sb, r = op[1], op[2]
            x0, y0 = r.position.x * SS, r.position.y * SS; x1, y1 = x0 + r.size.x * SS, y0 + r.size.y * SS
            rad = sb.corner * SS
            bw = sb.border * SS
            if sb.shadow_size > 0:
                for g in range(sb.shadow_size, 0, -2):
                    c = sb.shadow_color
                    d.rounded_rectangle([x0 - g*SS, y0 - g*SS, x1 + g*SS, y1 + g*SS], radius=rad + g*SS, outline=(int(c.r*255), int(c.g*255), int(c.b*255), int(c.a*255*(1-g/(sb.shadow_size+1)))), width=2*SS)
            d.rounded_rectangle([x0, y0, x1, y1], radius=rad, fill=rgba(sb.bg_color))
            if bw > 0:
                # StyleBoxFlat draws the border INSIDE the rect
                d.rounded_rectangle([x0, y0, x1, y1], radius=rad, outline=rgba(sb.border_color), width=int(bw))
        img = Image.alpha_composite(img, layer)
    return img.resize((w, h), Image.LANCZOS)

def font(sz):
    for p in ("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",):
        if os.path.exists(p): return ImageFont.truetype(p, sz)
    return ImageFont.load_default()

LIME, INK, MINT = C("b4d84a"), C("151815"), C("eaf9d6")
SKINS = {
    "classic": {"bg": C("eaf9d6"), "lane": C("cfe597"), "note": C("151815"), "long": C("2b3a12"), "line": C("a6cf3a"), "fx": C("b4d84a")},
    "midnight": {"bg": C("0f120e"), "lane": C("2a3326"), "note": C("b4d84a"), "long": C("7fb02a"), "line": C("f2f8e6"), "fx": C("b4d84a")},
    "mono": {"bg": C("ffffff"), "lane": C("dddddd"), "note": C("111111"), "long": C("444444"), "line": C("111111"), "fx": C("999999")},
}

def icon_sheet(path):
    names = ["plus", "list", "globe", "gear", "heart", "pencil", "dots", "play", "pause", "back", "x", "pan", "tap", "hold", "select", "undo", "redo", "trash", "copy", "all", "zoom_in", "zoom_out", "metro", "clock", "save", "help", "check", "info", "grid", "minus", "bg", "video", "sparkle", "palette", "text", "picture", "gif", "split", "up", "down"]
    cols, cell, S = 6, 150, 72
    rows = (len(names) + cols - 1) // cols
    sheet = Image.new("RGBA", (cols * cell, rows * cell), (240, 245, 230, 255))
    dr = ImageDraw.Draw(sheet)
    for i, n in enumerate(names):
        ic = ns["DIcon"](); ic.kind = n; ic.col = LIME; ic.size = V2(S, S); ic.filled = False
        ic._draw()
        tile = paint(ic, S, S, INK)
        bx, by = (i % cols) * cell + (cell - S) // 2, (i // cols) * cell + 14
        sheet.paste(tile, (bx, by))
        dr.text(((i % cols) * cell + cell // 2, by + S + 22), n, fill=(20, 24, 20), font=font(13), anchor="mm")
    sheet.convert("RGB").save(path)

def notes_sheet(path):
    tw, th = 56, 40   # tap
    out = []
    taps, longs = ns["NoteArt"].TAP_STYLES, ns["NoteArt"].LONG_STYLES
    cellw, cellh = 92, 300
    longw = 180
    W = longw * len(longs) + 70
    H = 3 * (190 + cellh + 40)
    sheet = Image.new("RGB", (W, H), (255, 255, 255))
    dr = ImageDraw.Draw(sheet)
    y0 = 0
    for pname, pal in SKINS.items():
        # taps (NORMAL, MISSED)
        row = Image.new("RGBA", (W, 190), (0, 0, 0, 0))
        dr.rectangle([0, y0, W, y0 + 190 + cellh + 40], fill=rgba(pal["bg"]))
        dr.text((8, y0 + 8), pname, fill=rgba(pal["note"]), font=font(16))
        for i, st in enumerate(taps):
            for j, state in enumerate((0, 3)):
                ctrl = ns["Control"](); ctrl.size = V2(cellw, 70)
                ns["NoteArt"].draw_tap(ctrl, R2(18, 18, 56, 40), st, pal, state)
                sheet.paste(paint(ctrl, cellw, 70, pal["bg"]).convert("RGB"), (110 + i * cellw, y0 + 28 + j * 70))
            dr.text((110 + i * cellw + 46, y0 + 172), st, fill=rgba(pal["note"]), font=font(12), anchor="mm")
        dr.text((8, y0 + 50), "tap", fill=rgba(pal["note"]), font=font(12))
        dr.text((8, y0 + 120), "missed", fill=rgba(pal["note"]), font=font(12))
        # longs: NORMAL, ACTIVE, INACTIVE side by side inside each cell
        y1 = y0 + 190
        for i, st in enumerate(longs):
            ctrl = ns["Control"](); ctrl.size = V2(longw, cellh)
            for j, state in enumerate((0, 1, 2)):
                ns["NoteArt"].draw_long(ctrl, R2(4 + j * 58, 20, 52, 230), 36.0, st, pal, state, 0.3, 46.0, ["block","pill","outline","bevel","chevron","block"][i])
            sheet.paste(paint(ctrl, longw, cellh, pal["bg"]).convert("RGB"), (70 + i * longw, y1))
            dr.text((70 + i * longw + 86, y1 + 276), st, fill=rgba(pal["note"]), font=font(12), anchor="mm")
        dr.text((8, y1 + 20), "long", fill=rgba(pal["note"]), font=font(12))
        dr.text((8, y1 + 40), "normal |", fill=rgba(pal["note"]), font=font(10))
        dr.text((8, y1 + 54), "held |", fill=rgba(pal["note"]), font=font(10))
        dr.text((8, y1 + 68), "lifted", fill=rgba(pal["note"]), font=font(10))
        y0 += 190 + cellh + 40
    sheet.save(path)

if __name__ == "__main__":
    out = sys.argv[1] if len(sys.argv) > 1 else "/tmp"
    os.makedirs(out, exist_ok=True)
    icon_sheet(os.path.join(out, "icons.png"))
    notes_sheet(os.path.join(out, "notes.png"))
    print("rendered to", out)
