class_name GifDecoder
extends RefCounted
## GIF87a / GIF89a decoder (portable, tested against Pillow). Godot has none. Frames are produced
## one at a time (open, then next() until done) so a long GIF never sits in memory at once.

var data := PackedByteArray()
var pos := 0
var w := 0
var h := 0
var gct := PackedByteArray()
var canvas := PackedByteArray()
var saved := PackedByteArray()
var prev_disposal := 0
var prev_rect: Array = [0, 0, 0, 0]
var error := ""

func _u16() -> int:
    var v: int = data[pos] | (data[pos + 1] << 8)
    pos += 2
    return v

func open(bytes: PackedByteArray) -> bool:
    data = bytes
    error = ""
    if data.size() < 14 or data.slice(0, 3).get_string_from_ascii() != "GIF":
        error = "not_gif"
        return false
    pos = 6
    w = _u16()
    h = _u16()
    var packed: int = data[pos]
    pos += 3
    if w <= 0 or h <= 0 or w > 4096 or h > 4096 or w * h > 4194304:
        error = "too_big"
        return false
    gct = PackedByteArray()
    if (packed & 0x80) != 0:
        var n: int = 3 * (2 << (packed & 7))
        gct = data.slice(pos, pos + n)
        pos += n
    canvas = PackedByteArray()
    canvas.resize(w * h * 4)
    prev_disposal = 0
    return true

func _sub_blocks() -> PackedByteArray:
    var out := PackedByteArray()
    while pos < data.size():
        var n: int = data[pos]
        pos += 1
        if n == 0:
            return out
        out.append_array(data.slice(pos, pos + n))
        pos += n
    error = "corrupt"
    return out

func _lzw(code: PackedByteArray, min_size: int, count: int) -> PackedByteArray:
    var out := PackedByteArray()
    out.resize(count)
    var prefix := PackedInt32Array()
    var suffix := PackedInt32Array()
    var first := PackedInt32Array()
    var stack := PackedByteArray()
    prefix.resize(4096)
    suffix.resize(4096)
    first.resize(4096)
    stack.resize(4097)
    var clear: int = 1 << min_size
    var size := min_size + 1
    var slot := clear + 2
    var old := -1
    var acc := 0
    var bits := 0
    var i := 0
    var n := 0
    for c in range(clear):
        suffix[c] = c
        first[c] = c
    while n < count:
        while bits < size:
            if i >= code.size():
                return out
            acc = acc | (code[i] << bits)
            i += 1
            bits += 8
        var cur: int = acc & ((1 << size) - 1)
        acc = acc >> size
        bits -= size
        if cur == clear:
            size = min_size + 1
            slot = clear + 2
            old = -1
            continue
        if cur == clear + 1:
            break
        if cur > slot or (cur == slot and old < 0):
            error = "corrupt"
            break
        if old >= 0 and slot < 4096:
            prefix[slot] = old
            first[slot] = first[old]
            suffix[slot] = first[cur] if cur < slot else first[old]
            slot += 1
            if slot == (1 << size) and size < 12:
                size += 1
        old = cur
        var sp := 0
        var k := cur
        while k >= clear and sp < 4096:
            stack[sp] = suffix[k]
            sp += 1
            k = prefix[k]
        stack[sp] = k
        sp += 1
        while sp > 0 and n < count:
            sp -= 1
            out[n] = stack[sp]
            n += 1
    return out

## Next composed frame: {"done": false, "rgba": w*h*4 bytes, "delay": seconds} or {"done": true}.
func next() -> Dictionary:
    var delay := 0.1
    var transparent := -1
    var disposal := 0
    while pos < data.size() and error == "":
        var tag: int = data[pos]
        pos += 1
        if tag == 0x3B:
            break
        if tag == 0x21:
            var label: int = data[pos]
            pos += 1
            if label == 0xF9 and pos + 5 < data.size():
                var flags: int = data[pos + 1]
                var d: int = data[pos + 2] | (data[pos + 3] << 8)
                delay = float(d) / 100.0 if d >= 2 else 0.1
                disposal = (flags >> 2) & 7
                if (flags & 1) != 0:
                    transparent = data[pos + 4]
            _sub_blocks()
        elif tag == 0x2C:
            var left := _u16()
            var top := _u16()
            var fw := _u16()
            var fh := _u16()
            var packed: int = data[pos]
            pos += 1
            var pal := gct
            if (packed & 0x80) != 0:
                var n: int = 3 * (2 << (packed & 7))
                pal = data.slice(pos, pos + n)
                pos += n
            var min_size: int = data[pos]
            pos += 1
            var code := _sub_blocks()
            if error != "" or min_size < 2 or min_size > 11 or fw <= 0 or fh <= 0 or fw * fh > 4194304 or pal.size() < 3:
                error = "corrupt"
                break
            _dispose()
            if disposal == 3:
                saved = canvas.duplicate()
            var idx := _lzw(code, min_size, fw * fh)
            if error != "":
                break
            _paint(idx, pal, transparent, left, top, fw, fh, (packed & 0x40) != 0)
            prev_disposal = disposal
            prev_rect = [left, top, fw, fh]
            return {"done": false, "rgba": canvas.duplicate(), "delay": delay}
        else:
            error = "corrupt"
    return {"done": true}

func _dispose() -> void:
    if prev_disposal == 2:
        for y in range(prev_rect[1], mini(prev_rect[1] + prev_rect[3], h)):
            for x in range(prev_rect[0], mini(prev_rect[0] + prev_rect[2], w)):
                canvas[(y * w + x) * 4 + 3] = 0
    elif prev_disposal == 3 and saved.size() == canvas.size():
        canvas = saved.duplicate()

func _paint(idx: PackedByteArray, pal: PackedByteArray, transparent: int, left: int, top: int, fw: int, fh: int, interlaced: bool) -> void:
    var rows := PackedInt32Array()
    rows.resize(fh)
    if interlaced:
        var r := 0
        var starts := [0, 4, 2, 1]
        var steps := [8, 8, 4, 2]
        for p in range(4):
            var y: int = starts[p]
            while y < fh:
                rows[r] = y
                r += 1
                y += steps[p]
    else:
        for y in range(fh):
            rows[y] = y
    var colors: int = pal.size()
    for src in range(fh):
        var dy: int = top + rows[src]
        if dy >= h:
            continue
        for x in range(mini(fw, w - left)):
            var c: int = idx[src * fw + x]
            if c == transparent or c * 3 + 2 >= colors:
                continue
            var o: int = (dy * w + left + x) * 4
            canvas[o] = pal[c * 3]
            canvas[o + 1] = pal[c * 3 + 1]
            canvas[o + 2] = pal[c * 3 + 2]
            canvas[o + 3] = 255
