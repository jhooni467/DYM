class_name FlacDecoder
extends RefCounted
## Lossless FLAC decoder in plain GDScript (no native library), written in the portable subset so
## the exact shipped source is unit-tested against ffmpeg (tools/tests/test_flac.py).
##
## Scope: mono / stereo, 4-32 bit, any sample rate, fixed + LPC + constant + verbatim subframes,
## all stereo decorrelation modes, wasted bits, header CRC-8 and frame CRC-16 verification.
## Streaming: the file is read in 1 MiB blocks and PCM is written to disk per frame, so RAM stays
## small however long the song is. Output is 16-bit PCM WAV (same rate / channels). Bit depths
## above 16 are rounded to 16 bits because AudioStreamWAV cannot play more than 16 bits.
## Speed is bounded by GDScript; run it on a Thread (AudioLoader does) and cache the result.
##
## Error codes (translated by the caller): open, not_flac, corrupt, channels, bits, truncated,
## crc, write, cancelled.

const CHUNK := 1048576
const MIN_AHEAD := 720896
const PAD := 16

var buf := PackedByteArray()
var bp := 0
var err := false
var ch0 := PackedInt32Array()
var ch1 := PackedInt32Array()
var res := PackedInt32Array()
var crc_tab := PackedInt32Array()
var hb_tab := PackedInt32Array()
var si_rate := 44100
var si_bps := 16
var si_ch := 2
var verify := true

static func idiv(a: int, b: int) -> int:
    return int(floorf(float(a) / float(b)))

static func _sx(v: int, bits: int) -> int:
    if bits <= 0:
        return 0
    if v >= (1 << (bits - 1)):
        return v - (1 << bits)
    return v

static func crc8(b: PackedByteArray, start: int, stop: int) -> int:
    var crc := 0
    for i in range(start, stop):
        crc = crc ^ b[i]
        for k in range(8):
            if (crc & 0x80) != 0:
                crc = ((crc << 1) ^ 0x07) & 0xFF
            else:
                crc = (crc << 1) & 0xFF
    return crc

static func _upper(b: PackedByteArray) -> String:
    var t := PackedByteArray()
    t.resize(b.size())
    for i in range(b.size()):
        var c: int = b[i]
        if c >= 97 and c <= 122:
            c -= 32
        t[i] = c
    return t.get_string_from_ascii()

## Vorbis-comment block (also used for Ogg Vorbis / Opus tags). Returns {title, artist, album}.
static func parse_comments(b: PackedByteArray, start: int, stop: int) -> Dictionary:
    var out := {"title": "", "artist": "", "album": ""}
    var p: int = start
    if p + 4 > stop:
        return out
    p += 4 + b.decode_u32(p)
    if p + 4 > stop:
        return out
    var n: int = b.decode_u32(p)
    p += 4
    for i in range(mini(n, 512)):
        if p + 4 > stop:
            break
        var ln: int = b.decode_u32(p)
        p += 4
        if ln < 0 or p + ln > stop:
            break
        var eq := -1
        for k in range(ln):
            if b[p + k] == 61:
                eq = k
                break
        if eq > 0:
            var key := _upper(b.slice(p, p + eq))
            var val := b.slice(p + eq + 1, p + ln).get_string_from_utf8()
            if key == "TITLE":
                out["title"] = val
            elif key == "ARTIST":
                out["artist"] = val
            elif key == "ALBUM":
                out["album"] = val
        p += ln
    return out

## Reads STREAMINFO + tags without decoding. Returns {"ok", "error", rate, channels, bits, total,
## data_off, min_block, max_block, title, artist, album, duration}.
static func read_info(path: String) -> Dictionary:
    var f := FileAccess.open(path, FileAccess.READ)
    if f == null:
        return {"ok": false, "error": "open"}
    var head := f.get_buffer(10)
    var base := 0
    if head.size() >= 10 and head.slice(0, 3).get_string_from_ascii() == "ID3":
        base = 10 + (((head[6] & 0x7F) << 21) | ((head[7] & 0x7F) << 14) | ((head[8] & 0x7F) << 7) | (head[9] & 0x7F))
    f.seek(base)
    var sig := f.get_buffer(4)
    if sig.size() < 4 or sig.get_string_from_ascii() != "fLaC":
        f.close()
        return {"ok": false, "error": "not_flac"}
    var info := {"ok": false, "error": "corrupt", "rate": 0, "channels": 0, "bits": 0, "total": 0, "data_off": 0, "min_block": 0, "max_block": 0, "title": "", "artist": "", "album": "", "duration": 0.0}
    var have_si := false
    var last := false
    var guard := 0
    while not last and guard < 256:
        guard += 1
        var hdr := f.get_buffer(4)
        if hdr.size() < 4:
            f.close()
            return {"ok": false, "error": "corrupt"}
        last = (hdr[0] & 0x80) != 0
        var typ: int = hdr[0] & 0x7F
        var ln: int = (hdr[1] << 16) | (hdr[2] << 8) | hdr[3]
        if typ == 0 or typ == 4:
            var body := f.get_buffer(ln)
            if body.size() < ln:
                f.close()
                return {"ok": false, "error": "corrupt"}
            if typ == 0:
                if ln < 34:
                    f.close()
                    return {"ok": false, "error": "corrupt"}
                info["min_block"] = (body[0] << 8) | body[1]
                info["max_block"] = (body[2] << 8) | body[3]
                var v := 0
                for k in range(8):
                    v = (v << 8) | body[10 + k]
                info["rate"] = (v >> 44) & 0xFFFFF
                info["channels"] = ((v >> 41) & 7) + 1
                info["bits"] = ((v >> 36) & 31) + 1
                info["total"] = v & 0xFFFFFFFFF
                have_si = true
            else:
                var tags := parse_comments(body, 0, ln)
                info["title"] = tags["title"]
                info["artist"] = tags["artist"]
                info["album"] = tags["album"]
        else:
            f.seek(f.get_position() + ln)
    info["data_off"] = f.get_position()
    f.close()
    if not have_si or int(info["rate"]) <= 0:
        return {"ok": false, "error": "corrupt"}
    if int(info["total"]) > 0:
        info["duration"] = float(info["total"]) / float(info["rate"])
    info["ok"] = true
    info["error"] = ""
    return info

func prepare() -> void:
    crc_tab.resize(256)
    for i in range(256):
        var c: int = i << 8
        for k in range(8):
            if (c & 0x8000) != 0:
                c = ((c << 1) ^ 0x8005) & 0xFFFF
            else:
                c = (c << 1) & 0xFFFF
        crc_tab[i] = c
    hb_tab.resize(256)
    for i in range(1, 256):
        var h := 0
        var t: int = i
        while t > 1:
            t = t >> 1
            h += 1
        hb_tab[i] = h

func rd(n: int) -> int:
    if n <= 0:
        return 0
    var bi: int = bp >> 3
    if bi + 6 > buf.size():
        err = true
        return 0
    var off: int = bp & 7
    var need: int = off + n
    var nb: int = (need + 7) >> 3
    var v := 0
    for k in range(nb):
        v = (v << 8) | buf[bi + k]
    bp += n
    return (v >> (nb * 8 - need)) & ((1 << n) - 1)

func rice(k: int) -> int:
    var bi: int = bp >> 3
    if bi + 8 > buf.size():
        err = true
        return 0
    var off: int = bp & 7
    var b: int = buf[bi] & (0xFF >> off)
    var left: int = 8 - off
    var q := 0
    while b == 0:
        q += left
        bi += 1
        if bi + 8 > buf.size():
            err = true
            return 0
        b = buf[bi]
        left = 8
    var hb: int = hb_tab[b]
    q += left - 1 - hb
    bp = (bi << 3) + 8 - hb
    var folded: int = q << k
    if k > 0:
        folded = folded | rd(k)
    return (folded >> 1) ^ (-(folded & 1))

func residual(n: int, order: int) -> bool:
    var method: int = rd(2)
    if method > 1:
        return false
    var pbits := 4
    var esc := 15
    if method == 1:
        pbits = 5
        esc = 31
    var porder: int = rd(4)
    var parts: int = 1 << porder
    if porder > 0 and (n & (parts - 1)) != 0:
        return false
    var idx := order
    var per: int = n >> porder
    for p in range(parts):
        var cnt: int = per
        if p == 0:
            cnt -= order
        if cnt < 0:
            return false
        var k: int = rd(pbits)
        if k == esc:
            var raw: int = rd(5)
            for i in range(cnt):
                res[idx + i] = _sx(rd(raw), raw)
        else:
            for i in range(cnt):
                res[idx + i] = rice(k)
        idx += cnt
        if err:
            return false
    return true

func subframe(c: int, n: int, bps0: int) -> bool:
    if rd(1) != 0:
        return false
    var t: int = rd(6)
    var wasted := 0
    if rd(1) == 1:
        wasted = 1
        while rd(1) == 0 and not err:
            wasted += 1
    var bps: int = bps0 - wasted
    if bps <= 0 or bps > 33 or err:
        return false
    var smp := PackedInt32Array()
    smp.resize(n)
    if t == 0:
        var cv: int = _sx(rd(bps), bps)
        for i in range(n):
            smp[i] = cv
    elif t == 1:
        for i in range(n):
            smp[i] = _sx(rd(bps), bps)
    elif t >= 8 and t <= 12:
        var order: int = t - 8
        if order > n:
            return false
        for i in range(order):
            smp[i] = _sx(rd(bps), bps)
        if not residual(n, order):
            return false
        if order == 0:
            for i in range(n):
                smp[i] = res[i]
        elif order == 1:
            for i in range(1, n):
                smp[i] = res[i] + smp[i - 1]
        elif order == 2:
            for i in range(2, n):
                smp[i] = res[i] + 2 * smp[i - 1] - smp[i - 2]
        elif order == 3:
            for i in range(3, n):
                smp[i] = res[i] + 3 * smp[i - 1] - 3 * smp[i - 2] + smp[i - 3]
        else:
            for i in range(4, n):
                smp[i] = res[i] + 4 * smp[i - 1] - 6 * smp[i - 2] + 4 * smp[i - 3] - smp[i - 4]
    elif t >= 32:
        var lorder: int = t - 31
        if lorder > n:
            return false
        for i in range(lorder):
            smp[i] = _sx(rd(bps), bps)
        var prec: int = rd(4) + 1
        if prec == 16:
            return false
        var shift: int = _sx(rd(5), 5)
        if shift < 0:
            return false
        var coefs := PackedInt32Array()
        coefs.resize(lorder)
        for j in range(lorder):
            coefs[j] = _sx(rd(prec), prec)
        if not residual(n, lorder):
            return false
        for i in range(lorder, n):
            var acc := 0
            for j in range(lorder):
                acc += coefs[j] * smp[i - 1 - j]
            smp[i] = res[i] + (acc >> shift)
    else:
        return false
    if wasted > 0:
        for i in range(n):
            smp[i] = smp[i] << wasted
    if c == 0:
        ch0 = smp
    else:
        ch1 = smp
    return not err

## Decodes the frame starting at byte `pos`. Returns {"ok", "error", "n", "end"}; samples are left in ch0 / ch1 (L / R).
func frame(pos: int, bend: int) -> Dictionary:
    bp = pos * 8
    err = false
    var sync: int = rd(16)
    if (sync >> 1) != 0x7FFC or (sync & 2) != 0:
        return {"ok": false, "error": "corrupt", "n": 0, "end": pos}
    var bs_code: int = rd(4)
    var sr_code: int = rd(4)
    var ch_code: int = rd(4)
    var bps_code: int = rd(3)
    if rd(1) != 0:
        return {"ok": false, "error": "corrupt", "n": 0, "end": pos}
    var b0: int = rd(8)
    var extra := 0
    if (b0 & 0x80) == 0:
        extra = 0
    elif (b0 & 0xE0) == 0xC0:
        extra = 1
    elif (b0 & 0xF0) == 0xE0:
        extra = 2
    elif (b0 & 0xF8) == 0xF0:
        extra = 3
    elif (b0 & 0xFC) == 0xF8:
        extra = 4
    elif (b0 & 0xFE) == 0xFC:
        extra = 5
    elif b0 == 0xFE:
        extra = 6
    else:
        return {"ok": false, "error": "corrupt", "n": 0, "end": pos}
    for i in range(extra):
        rd(8)
    var n := 0
    if bs_code == 0:
        return {"ok": false, "error": "corrupt", "n": 0, "end": pos}
    elif bs_code == 1:
        n = 192
    elif bs_code <= 5:
        n = 576 << (bs_code - 2)
    elif bs_code == 6:
        n = rd(8) + 1
    elif bs_code == 7:
        n = rd(16) + 1
    else:
        n = 256 << (bs_code - 8)
    if sr_code == 12:
        rd(8)
    elif sr_code == 13 or sr_code == 14:
        rd(16)
    elif sr_code == 15:
        return {"ok": false, "error": "corrupt", "n": 0, "end": pos}
    var bps: int = si_bps
    if bps_code == 1:
        bps = 8
    elif bps_code == 2:
        bps = 12
    elif bps_code == 4:
        bps = 16
    elif bps_code == 5:
        bps = 20
    elif bps_code == 6:
        bps = 24
    elif bps_code == 7:
        bps = 32
    elif bps_code == 3:
        return {"ok": false, "error": "corrupt", "n": 0, "end": pos}
    var nch := 2
    if ch_code <= 7:
        nch = ch_code + 1
    elif ch_code > 10:
        return {"ok": false, "error": "corrupt", "n": 0, "end": pos}
    if nch > 2:
        return {"ok": false, "error": "channels", "n": 0, "end": pos}
    var hend: int = bp >> 3
    var hcrc: int = rd(8)
    if err or crc8(buf, pos, hend) != hcrc:
        return {"ok": false, "error": "crc", "n": 0, "end": pos}
    res.resize(n)
    for c in range(nch):
        var sb: int = bps
        if (ch_code == 8 and c == 1) or (ch_code == 9 and c == 0) or (ch_code == 10 and c == 1):
            sb += 1
        if not subframe(c, n, sb):
            return {"ok": false, "error": "corrupt", "n": 0, "end": pos}
    bp = ((bp + 7) >> 3) << 3
    var fend: int = bp >> 3
    var stored: int = rd(16)
    if err or fend + 2 > bend:
        return {"ok": false, "error": "truncated", "n": 0, "end": pos}
    if verify:
        var crc := 0
        for i in range(pos, fend):
            crc = ((crc << 8) & 0xFFFF) ^ crc_tab[((crc >> 8) ^ buf[i]) & 0xFF]
        if crc != stored:
            return {"ok": false, "error": "crc", "n": 0, "end": pos}
    if ch_code == 8:
        for i in range(n):
            ch1[i] = ch0[i] - ch1[i]
    elif ch_code == 9:
        for i in range(n):
            ch0[i] = ch1[i] + ch0[i]
    elif ch_code == 10:
        for i in range(n):
            var side: int = ch1[i]
            var mid: int = (ch0[i] << 1) | (side & 1)
            ch0[i] = (mid + side) >> 1
            ch1[i] = (mid - side) >> 1
    return {"ok": true, "error": "", "n": n, "end": bp >> 3}

func _pcm(v: int, bps: int) -> int:
    if bps == 16:
        return v
    if bps > 16:
        var sh: int = bps - 16
        var r: int = (v + (1 << (sh - 1))) >> sh
        if r > 32767:
            return 32767
        return r
    return v << (16 - bps)

## Streams `path` into a 16-bit PCM WAV at out_path. job: {"cancel": bool, "progress": 0..1000}.
## Returns {"ok", "error", "frames", "rate", "channels"}.
func run(path: String, out_path: String, job: Dictionary) -> Dictionary:
    prepare()
    var info := FlacDecoder.read_info(path)
    if not info["ok"]:
        return {"ok": false, "error": info["error"], "frames": 0, "rate": 0, "channels": 0}
    var nch: int = info["channels"]
    si_rate = info["rate"]
    si_bps = info["bits"]
    si_ch = nch
    if nch > 2:
        return {"ok": false, "error": "channels", "frames": 0, "rate": si_rate, "channels": nch}
    if si_bps < 4 or si_bps > 32:
        return {"ok": false, "error": "bits", "frames": 0, "rate": si_rate, "channels": nch}
    var fin := FileAccess.open(path, FileAccess.READ)
    if fin == null:
        return {"ok": false, "error": "open", "frames": 0, "rate": si_rate, "channels": nch}
    var fout := FileAccess.open(out_path, FileAccess.WRITE)
    if fout == null:
        fin.close()
        return {"ok": false, "error": "write", "frames": 0, "rate": si_rate, "channels": nch}
    fout.store_buffer(WavIO.header(si_rate, nch, 0))
    var flen: int = fin.get_length()
    fin.seek(int(info["data_off"]))
    buf = PackedByteArray()
    var pos := 0
    var bend := 0
    var eof := false
    var frames := 0
    var fail := ""
    var pad := PackedByteArray()
    pad.resize(PAD)
    pad.fill(255)
    while true:
        if bend - pos < MIN_AHEAD and not eof:
            var keep := buf.slice(pos, bend)
            var more := fin.get_buffer(CHUNK)
            if more.size() < CHUNK:
                eof = true
            keep.append_array(more)
            bend = keep.size()
            keep.append_array(pad)
            buf = keep
            pos = 0
            job["progress"] = idiv(mini(int(fin.get_position()), flen) * 1000, maxi(flen, 1))
        if bend - pos < 6:
            break
        if job.get("cancel", false):
            fail = "cancelled"
            break
        var r := frame(pos, bend)
        if not r["ok"]:
            fail = r["error"]
            break
        var n: int = r["n"]
        var out := PackedByteArray()
        out.resize(n * nch * 2)
        if nch == 1:
            for i in range(n):
                out.encode_s16(i * 2, _pcm(ch0[i], si_bps))
        else:
            for i in range(n):
                out.encode_s16(i * 4, _pcm(ch0[i], si_bps))
                out.encode_s16(i * 4 + 2, _pcm(ch1[i], si_bps))
        fout.store_buffer(out)
        frames += n
        pos = int(r["end"])
    fin.close()
    if fail == "":
        if int(info["total"]) > 0 and frames < int(info["total"]):
            fail = "truncated"
        elif frames == 0:
            fail = "corrupt"
    if fail != "":
        fout.close()
        return {"ok": false, "error": fail, "frames": frames, "rate": si_rate, "channels": nch}
    fout.seek(0)
    fout.store_buffer(WavIO.header(si_rate, nch, frames * nch * 2))
    fout.close()
    job["progress"] = 1000
    return {"ok": true, "error": "", "frames": frames, "rate": si_rate, "channels": nch}
