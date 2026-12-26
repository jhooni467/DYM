class_name AudioProbe
extends RefCounted
## Identifies what an audio file REALLY is from its bytes (never from the extension) and extracts
## metadata, without decoding it. Portable subset: unit-tested against ffprobe (tools/tests).
##
## probe(path) returns a Dictionary:
##   ok          bool    recognised as an audio file that is structurally complete
##   error       String  "" or a code: open | empty | not_audio | corrupt | unsupported_format
##   supported   bool    DYM can play it (decoder exists)
##   reason      String  when not supported: unsupported_codec | unsupported_format | channels | corrupt
##   container   String  display name (FLAC, WAV, AIFF, MP3, Ogg, MP4/M4A, AAC (ADTS), ...)
##   codec       String  display name (FLAC, PCM 16-bit, MP3, Vorbis, Opus, AAC-LC, ALAC, ...)
##   ext         String  canonical extension for supported formats (flac, wav, aiff, mp3, ogg)
##   sample_rate, channels, bits, duration (s), bitrate (bit/s), title, artist, album
##   mode        String  how DYM plays it: "direct" (Godot decodes it) | "convert" (decoded/converted
##                       to a 16-bit WAV cache first: FLAC, 24/32-bit/float WAV, AIFF)
##   fmt         Dictionary  PCM layout for WavIO.convert (data_off, data_len, kind, be, ...)

const MAX_MOOV := 33554432

# MP4 box types as big-endian integers
const MOOV := 0x6D6F6F76
const TRAK := 0x7472616B
const MDIA := 0x6D646961
const MINF := 0x6D696E66
const STBL := 0x7374626C
const STSD := 0x73747364
const MDHD := 0x6D646864
const MVHD := 0x6D766864
const HDLR := 0x68646C72
const UDTA := 0x75647461
const META := 0x6D657461
const ILST := 0x696C7374
const DATA := 0x64617461
const ESDS := 0x65736473
const T_NAM := 0xA96E616D
const T_ART := 0xA9415254
const T_ALB := 0xA9616C62
const MP4A := 0x6D703461
const ALAC := 0x616C6163

const MP3_BR := {
    "11": [0, 32, 64, 96, 128, 160, 192, 224, 256, 288, 320, 352, 384, 416, 448],
    "12": [0, 32, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 384],
    "13": [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320],
    "21": [0, 32, 48, 56, 64, 80, 96, 112, 128, 144, 160, 176, 192, 224, 256],
    "22": [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160],
    "23": [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160],
}
const ADTS_RATES := [96000, 88200, 64000, 48000, 44100, 32000, 24000, 22050, 16000, 12000, 11025, 8000, 7350]

static func idiv(a: int, b: int) -> int:
    return int(floorf(float(a) / float(b)))

static func _res() -> Dictionary:
    return {"ok": false, "error": "", "supported": false, "reason": "", "container": "", "codec": "", "ext": "", "sample_rate": 0, "channels": 0, "bits": 0, "duration": 0.0, "bitrate": 0, "title": "", "artist": "", "album": "", "mode": "direct", "fmt": {}, "size": 0}

static func _fail(code: String) -> Dictionary:
    var r := _res()
    r["error"] = code
    return r

static func _be32(b: PackedByteArray, i: int) -> int:
    return (b[i] << 24) | (b[i + 1] << 16) | (b[i + 2] << 8) | b[i + 3]

static func _be16(b: PackedByteArray, i: int) -> int:
    return (b[i] << 8) | b[i + 1]

static func _ascii(b: PackedByteArray, i: int, n: int) -> String:
    return b.slice(i, i + n).get_string_from_ascii()

static func _syncsafe(b: PackedByteArray, i: int) -> int:
    return ((b[i] & 0x7F) << 21) | ((b[i + 1] & 0x7F) << 14) | ((b[i + 2] & 0x7F) << 7) | (b[i + 3] & 0x7F)

static func _unsupported(r: Dictionary, container: String, codec: String, reason: String) -> Dictionary:
    r["ok"] = true
    r["supported"] = false
    r["reason"] = reason
    r["container"] = container
    r["codec"] = codec
    return r

static func _pcm_name(bits: int, is_float: bool) -> String:
    if is_float:
        return "PCM float " + str(bits) + "-bit"
    return "PCM " + str(bits) + "-bit"

## ---- ID3v2 text --------------------------------------------------------------------------
static func _id3_text(b: PackedByteArray) -> String:
    if b.size() < 2:
        return ""
    var enc: int = b[0]
    var body := b.slice(1)
    var n := body.size()
    if enc == 0:
        return _trim(body).get_string_from_ascii()
    if enc == 3:
        return _trim(body).get_string_from_utf8()
    var be := enc == 2
    var start := 0
    if n >= 2 and body[0] == 0xFF and body[1] == 0xFE:
        start = 2
        be = false
    elif n >= 2 and body[0] == 0xFE and body[1] == 0xFF:
        start = 2
        be = true
    var u := PackedByteArray()
    u.resize(n - start - ((n - start) % 2))
    for i in range(0, u.size(), 2):
        if be:
            u[i] = body[start + i + 1]
            u[i + 1] = body[start + i]
        else:
            u[i] = body[start + i]
            u[i + 1] = body[start + i + 1]
    return _trim(u).get_string_from_utf16()

static func _trim(b: PackedByteArray) -> PackedByteArray:
    var n: int = b.size()
    while n > 0 and b[n - 1] == 0:
        n -= 1
    return b.slice(0, n)

## Parses an ID3v2 tag at `base`. Returns {"size": total bytes incl. header, title, artist, album}.
static func id3v2(f: FileAccess, base: int) -> Dictionary:
    var out := {"size": 0, "title": "", "artist": "", "album": ""}
    f.seek(base)
    var h := f.get_buffer(10)
    if h.size() < 10 or h.slice(0, 3).get_string_from_ascii() != "ID3":
        return out
    var ver: int = h[3]
    var total: int = 10 + _syncsafe(h, 6)
    out["size"] = total
    var body := f.get_buffer(mini(total - 10, 1048576))
    var p := 0
    var idl := 4
    var hl := 10
    if ver == 2:
        idl = 3
        hl = 6
    while p + hl < body.size():
        if body[p] == 0:
            break
        var fid := _ascii(body, p, idl)
        var fl := 0
        if ver == 2:
            fl = (body[p + 3] << 16) | (body[p + 4] << 8) | body[p + 5]
        elif ver == 4:
            fl = _syncsafe(body, p + 4)
        else:
            fl = _be32(body, p + 4)
        if fl <= 0 or p + hl + fl > body.size():
            break
        var txt := _id3_text(body.slice(p + hl, p + hl + fl))
        if fid == "TIT2" or fid == "TT2":
            out["title"] = txt
        elif fid == "TPE1" or fid == "TP1":
            out["artist"] = txt
        elif fid == "TALB" or fid == "TAL":
            out["album"] = txt
        p += hl + fl
    return out

## ---- MP3 ---------------------------------------------------------------------------------
## Parses an MPEG audio frame header at i. Returns {} when it is not a valid header.
static func mp3_frame(b: PackedByteArray, i: int) -> Dictionary:
    if i + 4 > b.size() or b[i] != 0xFF or (b[i + 1] & 0xE0) != 0xE0:
        return {}
    var ver: int = (b[i + 1] >> 3) & 3
    var layer: int = (b[i + 1] >> 1) & 3
    var bri: int = b[i + 2] >> 4
    var sri: int = (b[i + 2] >> 2) & 3
    if ver == 1 or layer == 0 or bri == 0 or bri == 15 or sri == 3:
        return {}
    var mpeg := 1
    if ver == 2:
        mpeg = 2
    elif ver == 0:
        mpeg = 3
    var lay: int = 4 - layer
    var key: String = str(1 if mpeg == 1 else 2) + str(lay)
    var tab: Array = MP3_BR[key]
    var br: int = tab[bri] * 1000
    var rates: Array = [44100, 48000, 32000]
    var rate: int = rates[sri]
    if mpeg == 2:
        rate = rate >> 1
    elif mpeg == 3:
        rate = rate >> 2
    var pad: int = (b[i + 2] >> 1) & 1
    var spf := 1152
    var flen := 0
    if lay == 1:
        spf = 384
        flen = (idiv(12 * br, rate) + pad) * 4
    elif lay == 2:
        flen = idiv(144 * br, rate) + pad
    else:
        if mpeg == 1:
            flen = idiv(144 * br, rate) + pad
        else:
            spf = 576
            flen = idiv(72 * br, rate) + pad
    var mono: bool = (b[i + 3] >> 6) == 3
    return {"mpeg": mpeg, "layer": lay, "bitrate": br, "rate": rate, "spf": spf, "len": flen, "channels": 1 if mono else 2}

static func _probe_mp3(f: FileAccess, size: int, start: int, tags: Dictionary) -> Dictionary:
    var r := _res()
    r["size"] = size
    var win := mini(size - start, 262144)
    f.seek(start)
    var b := f.get_buffer(win)
    var found := -1
    var fr := {}
    for i in range(0, b.size() - 4):
        if b[i] == 0xFF and (b[i + 1] & 0xE0) == 0xE0:
            var h := mp3_frame(b, i)
            if h.is_empty():
                continue
            var nx: int = i + int(h["len"])
            if nx + 4 <= b.size() and mp3_frame(b, nx).is_empty():
                continue
            found = i
            fr = h
            break
    if found < 0:
        return _fail("not_audio")
    var frames := 0
    var side: int = 32
    if int(fr["mpeg"]) == 1:
        side = 17 if int(fr["channels"]) == 1 else 32
    else:
        side = 9 if int(fr["channels"]) == 1 else 17
    var tpos: int = found + 4 + side
    if tpos + 12 <= b.size():
        var tg := _ascii(b, tpos, 4)
        if tg == "Xing" or tg == "Info":
            if (_be32(b, tpos + 4) & 1) != 0:
                frames = _be32(b, tpos + 8)
    if frames == 0 and found + 36 + 18 <= b.size() and _ascii(b, found + 36, 4) == "VBRI":
        frames = _be32(b, found + 36 + 14)
    var rate: int = fr["rate"]
    var dur := 0.0
    var tail := 0
    f.seek(maxi(size - 128, 0))
    var t128 := f.get_buffer(128)
    if t128.size() == 128 and t128.slice(0, 3).get_string_from_ascii() == "TAG":
        tail = 128
    if frames > 0:
        dur = float(frames) * float(fr["spf"]) / float(rate)
    else:
        dur = float(size - start - found - tail) * 8.0 / float(fr["bitrate"])
    r["ok"] = true
    r["supported"] = true
    r["container"] = "MP3"
    r["codec"] = "MP3"
    r["ext"] = "mp3"
    r["sample_rate"] = rate
    r["channels"] = fr["channels"]
    r["duration"] = dur
    r["bitrate"] = int(float(size - start - found - tail) * 8.0 / maxf(dur, 0.001)) if frames > 0 else int(fr["bitrate"])
    r["title"] = tags["title"]
    r["artist"] = tags["artist"]
    r["album"] = tags["album"]
    return r

## ---- ADTS AAC ----------------------------------------------------------------------------
static func _probe_adts(f: FileAccess, size: int, start: int, tags: Dictionary) -> Dictionary:
    var r := _res()
    r["size"] = size
    var pos: int = start
    var frames := 0
    var rate := 0
    var ch := 0
    var profile := 0
    var guard := 0
    while pos + 7 <= size and guard < 400000:
        guard += 1
        f.seek(pos)
        var h := f.get_buffer(7)
        if h.size() < 7 or h[0] != 0xFF or (h[1] & 0xF6) != 0xF0:
            break
        var sfi: int = (h[2] >> 2) & 15
        if sfi > 12:
            break
        var flen: int = ((h[3] & 3) << 11) | (h[4] << 3) | (h[5] >> 5)
        if flen < 7:
            break
        if frames == 0:
            rate = ADTS_RATES[sfi]
            ch = ((h[2] & 1) << 2) | (h[3] >> 6)
            profile = (h[2] >> 6) + 1
        frames += 1
        pos += flen
    if frames < 3:
        return _fail("not_audio")
    var names := ["AAC Main", "AAC-LC", "AAC SSR", "AAC LTP"]
    r = _unsupported(r, "AAC (ADTS)", names[profile - 1] if profile <= 4 else "AAC", "unsupported_codec")
    r["sample_rate"] = rate
    r["channels"] = ch
    r["duration"] = float(frames) * 1024.0 / float(maxi(rate, 1))
    r["bitrate"] = int(float(pos - start) * 8.0 / maxf(float(r["duration"]), 0.001))
    r["title"] = tags["title"]
    r["artist"] = tags["artist"]
    r["album"] = tags["album"]
    return r

## ---- WAV ---------------------------------------------------------------------------------
static func _probe_wav(f: FileAccess, size: int) -> Dictionary:
    var r := _res()
    r["size"] = size
    var tag := 0
    var ch := 0
    var rate := 0
    var bits := 0
    var have_fmt := false
    var avg_bytes := 0
    var data_off := -1
    var data_len := 0
    var pos := 12
    var guard := 0
    while pos + 8 <= size and guard < 512:
        guard += 1
        f.seek(pos)
        var h := f.get_buffer(8)
        if h.size() < 8:
            break
        var id := _ascii(h, 0, 4)
        var ln: int = h.decode_u32(4)
        if id == "fmt ":
            var fb := f.get_buffer(mini(ln, 40))
            if fb.size() < 16:
                return _fail("corrupt")
            tag = fb.decode_u16(0)
            ch = fb.decode_u16(2)
            rate = fb.decode_u32(4)
            bits = fb.decode_u16(14)
            avg_bytes = fb.decode_u32(8)
            if tag == 0xFFFE and fb.size() >= 26:
                tag = fb.decode_u16(24)
            have_fmt = true
        elif id == "data":
            data_off = pos + 8
            data_len = ln
            if ln == 0 or ln == 0xFFFFFFFF:
                data_len = size - data_off
            elif data_off + ln > size:
                return _fail("corrupt")
        elif id == "LIST" and ln >= 4 and ln < 65536:
            var lb := f.get_buffer(ln)
            if lb.size() == ln and _ascii(lb, 0, 4) == "INFO":
                var q := 4
                while q + 8 <= lb.size():
                    var sid := _ascii(lb, q, 4)
                    var sl: int = lb.decode_u32(q + 4)
                    if q + 8 + sl > lb.size():
                        break
                    var txt := _trim(lb.slice(q + 8, q + 8 + sl)).get_string_from_utf8()
                    if sid == "INAM":
                        r["title"] = txt
                    elif sid == "IART":
                        r["artist"] = txt
                    elif sid == "IPRD":
                        r["album"] = txt
                    q += 8 + sl + (sl & 1)
        if id == "data" and (ln == 0 or ln == 0xFFFFFFFF):
            break
        pos += 8 + ln + (ln & 1)
    if not have_fmt or data_off < 0 or ch <= 0 or rate <= 0:
        return _fail("corrupt")
    r["ok"] = true
    r["container"] = "WAV"
    r["sample_rate"] = rate
    r["channels"] = ch
    r["bits"] = bits
    var is_float := tag == 3
    if tag == 1 or tag == 3:
        r["codec"] = _pcm_name(bits, is_float)
        var ok_bits: bool = (tag == 1 and (bits == 8 or bits == 16 or bits == 24 or bits == 32)) or (tag == 3 and (bits == 32 or bits == 64))
        if not ok_bits:
            return _unsupported(r, "WAV", r["codec"], "unsupported_codec")
        var fb2: int = idiv(bits, 8) * ch
        data_len = data_len - (data_len % fb2)
        if data_len <= 0:
            return _fail("corrupt")
        r["duration"] = float(idiv(data_len, fb2)) / float(rate)
        r["bitrate"] = rate * ch * bits
        if ch > 2:
            return _unsupported(r, "WAV", r["codec"], "channels")
        r["supported"] = true
        r["ext"] = "wav"
        r["fmt"] = {"data_off": data_off, "data_len": data_len, "channels": ch, "rate": rate, "bits": bits, "kind": "float" if is_float else "int", "be": false, "unsigned8": bits == 8}
        r["mode"] = "direct" if (tag == 1 and bits == 16) else "convert"
        return r
    var names := {2: "MS ADPCM", 6: "A-law", 7: "mu-law", 0x11: "IMA ADPCM", 0x55: "MP3 in WAV", 0xFF: "AAC in WAV", 0x161: "WMA", 0x160: "WMA"}
    r["codec"] = names.get(tag, "WAVE format 0x%X" % tag)
    r["supported"] = false
    r["reason"] = "unsupported_codec"
    if rate > 0 and ch > 0 and data_len > 0:
        r["duration"] = float(data_len) / float(maxi(avg_bytes, 1)) if avg_bytes > 0 else 0.0
    return r

## ---- AIFF --------------------------------------------------------------------------------
static func _probe_aiff(f: FileAccess, size: int, aifc: bool) -> Dictionary:
    var r := _res()
    r["size"] = size
    var ch := 0
    var frames := 0
    var bits := 0
    var rate := 0
    var comp := "NONE"
    var data_off := -1
    var data_len := 0
    var pos := 12
    var guard := 0
    while pos + 8 <= size and guard < 256:
        guard += 1
        f.seek(pos)
        var h := f.get_buffer(8)
        if h.size() < 8:
            break
        var id := _ascii(h, 0, 4)
        var ln: int = _be32(h, 4)
        if id == "COMM":
            var cb := f.get_buffer(mini(ln, 64))
            if cb.size() < 18:
                return _fail("corrupt")
            ch = _be16(cb, 0)
            frames = _be32(cb, 2)
            bits = _be16(cb, 6)
            var ex: int = _be16(cb, 8) & 0x7FFF
            var mant: float = float(_be32(cb, 10)) * 4294967296.0 + float(_be32(cb, 14))
            rate = int(floorf(mant * pow(2.0, float(ex - 16383 - 63)) + 0.5))
            if aifc and cb.size() >= 22:
                comp = _ascii(cb, 18, 4)
        elif id == "SSND":
            var sb := f.get_buffer(8)
            if sb.size() < 8:
                return _fail("corrupt")
            data_off = pos + 8 + 8 + _be32(sb, 0)
            data_len = ln - 8 - _be32(sb, 0)
            if data_off + data_len > size:
                data_len = size - data_off
        elif id == "NAME" and ln < 4096:
            r["title"] = _trim(f.get_buffer(ln)).get_string_from_utf8()
        elif id == "AUTH" and ln < 4096:
            r["artist"] = _trim(f.get_buffer(ln)).get_string_from_utf8()
        pos += 8 + ln + (ln & 1)
    if ch <= 0 or rate <= 0 or data_off < 0:
        return _fail("corrupt")
    r["ok"] = true
    r["container"] = "AIFF-C" if aifc else "AIFF"
    r["sample_rate"] = rate
    r["channels"] = ch
    r["bits"] = bits
    var kind := "int"
    var be := true
    var okc := false
    if comp == "NONE" or comp == "twos":
        okc = bits == 8 or bits == 16 or bits == 24 or bits == 32
    elif comp == "sowt":
        be = false
        okc = bits == 16
    elif comp == "fl32" or comp == "FL32":
        kind = "float"
        okc = bits == 32
    r["codec"] = _pcm_name(bits, kind == "float") if okc else ("AIFF-C " + comp)
    if not okc:
        r["supported"] = false
        r["reason"] = "unsupported_codec"
        return r
    var fb: int = idiv(bits, 8) * ch
    data_len = data_len - (data_len % fb)
    if data_len <= 0:
        return _fail("corrupt")
    r["duration"] = float(idiv(data_len, fb)) / float(rate)
    r["bitrate"] = rate * ch * bits
    if ch > 2:
        r["supported"] = false
        r["reason"] = "channels"
        return r
    r["supported"] = true
    r["ext"] = "aiff"
    r["mode"] = "convert"
    r["fmt"] = {"data_off": data_off, "data_len": data_len, "channels": ch, "rate": rate, "bits": bits, "kind": kind, "be": be, "unsigned8": false}
    return r

## ---- Ogg ---------------------------------------------------------------------------------
static func _probe_ogg(f: FileAccess, size: int) -> Dictionary:
    var r := _res()
    r["size"] = size
    f.seek(0)
    var b := f.get_buffer(mini(size, 131072))
    var packets: Array = []
    var cur := PackedByteArray()
    var pos := 0
    var guard := 0
    while pos + 27 <= b.size() and packets.size() < 2 and guard < 64:
        guard += 1
        if _ascii(b, pos, 4) != "OggS":
            break
        var nseg: int = b[pos + 26]
        if pos + 27 + nseg > b.size():
            break
        var dp: int = pos + 27 + nseg
        var complete := true
        for s in range(nseg):
            var lv: int = b[pos + 27 + s]
            if dp + lv > b.size():
                complete = false
                break
            cur.append_array(b.slice(dp, dp + lv))
            dp += lv
            if lv < 255:
                packets.append(cur)
                cur = PackedByteArray()
        if not complete:
            break
        pos = dp
    if packets.size() == 0:
        return _fail("corrupt")
    var p0: PackedByteArray = packets[0]
    var rate := 0
    var ch := 0
    var pre := 0
    var kind := ""
    var tags_off := 0
    if p0.size() >= 19 and _ascii(p0, 0, 8) == "OpusHead":
        kind = "opus"
        ch = p0[9]
        pre = p0.decode_u16(10)
        rate = 48000
        tags_off = 8
    elif p0.size() >= 30 and p0[0] == 1 and _ascii(p0, 1, 6) == "vorbis":
        kind = "vorbis"
        ch = p0[11]
        rate = p0.decode_u32(12)
        tags_off = 7
    elif p0.size() >= 5 and p0[0] == 0x7F and _ascii(p0, 1, 4) == "FLAC":
        return _unsupported(_ok(r), "Ogg", "FLAC in Ogg", "unsupported_codec")
    elif _ascii(p0, 0, 5) == "Speex":
        return _unsupported(_ok(r), "Ogg", "Speex", "unsupported_codec")
    elif p0.size() > 7 and p0[0] == 0x80 and _ascii(p0, 1, 6) == "theora":
        return _unsupported(_ok(r), "Ogg", "Theora video", "unsupported_format")
    else:
        return _unsupported(_ok(r), "Ogg", "unknown", "unsupported_codec")
    if packets.size() >= 2:
        var p1: PackedByteArray = packets[1]
        var okc: bool = (kind == "opus" and p1.size() > 8 and _ascii(p1, 0, 8) == "OpusTags") or (kind == "vorbis" and p1.size() > 7 and p1[0] == 3)
        if okc:
            var tg := FlacDecoder.parse_comments(p1, tags_off, p1.size())
            r["title"] = tg["title"]
            r["artist"] = tg["artist"]
            r["album"] = tg["album"]
    # duration from the last page's granule position
    var tail_n := mini(size, 65536)
    f.seek(size - tail_n)
    var tb := f.get_buffer(tail_n)
    var gp := -1
    var i: int = tb.size() - 27
    while i >= 0:
        if tb[i] == 0x4F and tb[i + 1] == 0x67 and tb[i + 2] == 0x67 and tb[i + 3] == 0x53 and tb[i + 4] == 0:
            var lo: int = tb.decode_u32(i + 6)
            var hi: int = tb.decode_u32(i + 10)
            if hi < 0x7FFFFFFF and not (hi == 0xFFFFFFFF and lo == 0xFFFFFFFF):
                gp = (hi << 32) | lo
            break
        i -= 1
    if gp <= 0:
        return _fail("corrupt")
    var dur: float = float(gp - pre) / float(rate) if kind == "opus" else float(gp) / float(rate)
    if dur <= 0.0:
        return _fail("corrupt")
    r["ok"] = true
    r["container"] = "Ogg"
    r["sample_rate"] = p0.decode_u32(12) if kind == "opus" else rate
    r["channels"] = ch
    r["duration"] = dur
    r["bitrate"] = int(float(size) * 8.0 / dur)
    if kind == "opus":
        r["codec"] = "Opus"
        r["supported"] = false
        r["reason"] = "unsupported_codec"
    else:
        r["codec"] = "Vorbis"
        r["supported"] = true
        r["ext"] = "ogg"
    return r

static func _ok(r: Dictionary) -> Dictionary:
    r["ok"] = true
    return r

## ---- MP4 / M4A ---------------------------------------------------------------------------
static func _mp4_walk(b: PackedByteArray, start: int, stop: int, path: Array, st: Dictionary) -> void:
    var p: int = start
    while p + 8 <= stop:
        var sz: int = _be32(b, p)
        var typ: int = _be32(b, p + 4)
        var hl := 8
        if sz == 1 and p + 16 <= stop:
            sz = (_be32(b, p + 8) << 32) | _be32(b, p + 12)
            hl = 16
        elif sz == 0:
            sz = stop - p
        if sz < hl or p + sz > stop:
            return
        var bs: int = p + hl
        var be: int = p + sz
        var depth: int = path.size()
        var parent := 0
        if depth > 0:
            parent = path[depth - 1]
        if typ == MVHD:
            var ver: int = b[bs]
            if ver == 1:
                st["mv_ts"] = _be32(b, bs + 20)
                st["mv_dur"] = (_be32(b, bs + 24) << 32) | _be32(b, bs + 28)
            else:
                st["mv_ts"] = _be32(b, bs + 12)
                st["mv_dur"] = _be32(b, bs + 16)
        elif typ == HDLR and parent == MDIA:
            st["cur_handler"] = _ascii(b, bs + 8, 4)
        elif typ == MDHD:
            var ver2: int = b[bs]
            if ver2 == 1:
                st["cur_ts"] = _be32(b, bs + 20)
                st["cur_dur"] = (_be32(b, bs + 24) << 32) | _be32(b, bs + 28)
            else:
                st["cur_ts"] = _be32(b, bs + 12)
                st["cur_dur"] = _be32(b, bs + 16)
        elif typ == STSD:
            if st.get("cur_handler", "") == "vide" and not st.has("v_cc") and int(_be32(b, bs + 4)) >= 1 and bs + 44 <= be:
                st["v_cc"] = _ascii(b, bs + 12, 4)
                st["v_w"] = _be16(b, bs + 40)
                st["v_h"] = _be16(b, bs + 42)
                st["v_dur"] = float(st.get("cur_dur", 0)) / float(maxi(int(st.get("cur_ts", 1)), 1))
            if not st.has("fourcc") and int(_be32(b, bs + 4)) >= 1 and bs + 16 <= be:
                var es: int = bs + 8
                var esz: int = _be32(b, es)
                var cc: int = _be32(b, es + 4)
                st["cur_cc"] = cc
                if st.get("cur_handler", "") == "soun" or st.get("cur_handler", "") == "":
                    st["cc_cand"] = cc
                    if es + 36 <= be:
                        st["cur_ch"] = _be16(b, es + 24)
                        st["cur_bits"] = _be16(b, es + 26)
                        st["cur_rate"] = _be16(b, es + 32)
                        var qt: int = _be16(b, es + 16)
                        var cs: int = es + 36
                        if qt == 1:
                            cs = es + 52
                        elif qt == 2:
                            cs = es + 72
                        if esz > 36 and es + esz <= be:
                            _mp4_audio_children(b, cs, es + esz, st)
        elif typ == T_NAM and parent == ILST:
            st["title"] = _mp4_text(b, bs, be)
        elif typ == T_ART and parent == ILST:
            st["artist"] = _mp4_text(b, bs, be)
        elif typ == T_ALB and parent == ILST:
            st["album"] = _mp4_text(b, bs, be)
        if typ == MOOV or typ == TRAK or typ == MDIA or typ == MINF or typ == STBL or typ == UDTA or typ == ILST:
            var np := path.duplicate()
            np.append(typ)
            if typ == TRAK:
                st["cur_handler"] = ""
                st["cc_cand"] = 0
            _mp4_walk(b, bs, be, np, st)
            if typ == TRAK and st.get("cur_handler", "") == "soun" and not st.has("fourcc"):
                st["fourcc"] = st["cc_cand"]
                st["a_ts"] = st.get("cur_ts", 0)
                st["a_dur"] = st.get("cur_dur", 0)
                st["a_ch"] = st.get("cur_ch", 0)
                st["a_bits"] = st.get("cur_bits", 0)
                st["a_rate"] = st.get("cur_rate", 0)
        elif typ == META:
            var np2 := path.duplicate()
            np2.append(typ)
            _mp4_walk(b, bs + 4, be, np2, st)
        p += sz

static func _mp4_text(b: PackedByteArray, bs: int, be: int) -> String:
    # item box -> 'data' box: size, type, version/flags (4), locale (4), text
    if bs + 16 > be or _be32(b, bs + 4) != DATA:
        return ""
    var dsz: int = _be32(b, bs)
    var end: int = mini(bs + dsz, be)
    return b.slice(bs + 16, end).get_string_from_utf8()

static func _mp4_audio_children(b: PackedByteArray, start: int, stop: int, st: Dictionary) -> void:
    var p: int = start
    while p + 8 <= stop:
        var sz: int = _be32(b, p)
        var typ: int = _be32(b, p + 4)
        if sz < 8 or p + sz > stop:
            return
        if typ == ESDS:
            _mp4_esds(b, p + 12, p + sz, st)
        elif typ == ALAC and sz >= 36:
            st["alac_bits"] = b[p + 8 + 4 + 5]
            st["alac_ch"] = b[p + 8 + 4 + 9]
            st["alac_rate"] = _be32(b, p + 8 + 4 + 20)
        p += sz

static func _mp4_esds(b: PackedByteArray, start: int, stop: int, st: Dictionary) -> void:
    var p: int = start
    var guard := 0
    while p + 2 <= stop and guard < 16:
        guard += 1
        var tag: int = b[p]
        p += 1
        var ln := 0
        for k in range(4):
            if p >= stop:
                return
            var c: int = b[p]
            p += 1
            ln = (ln << 7) | (c & 0x7F)
            if (c & 0x80) == 0:
                break
        if tag == 3:
            p += 2
            var fl: int = b[p]
            p += 1
            if (fl & 0x80) != 0:
                p += 2
            if (fl & 0x40) != 0:
                p += 1 + b[p]
            if (fl & 0x20) != 0:
                p += 2
        elif tag == 4:
            st["oti"] = b[p]
            st["avg_br"] = _be32(b, p + 9)
            p += 13
        elif tag == 5:
            if p + 2 <= stop:
                var aot: int = b[p] >> 3
                st["aot"] = aot
            return
        else:
            p += ln

## Video track of an MP4 / MOV: {"ok", "codec", "duration", "w", "h"}. Used to reject broken files
## before they reach Android's decoder.
static func video_info(path: String) -> Dictionary:
    var bad := {"ok": false, "codec": "", "duration": 0.0, "w": 0, "h": 0}
    var f := FileAccess.open(path, FileAccess.READ)
    if f == null:
        return bad
    var size: int = f.get_length()
    var pos := 0
    var moov := PackedByteArray()
    var has_data := false
    var guard := 0
    while pos + 8 <= size and guard < 4096:
        guard += 1
        f.seek(pos)
        var h := f.get_buffer(16)
        if h.size() < 8:
            break
        var sz: int = _be32(h, 0)
        var typ := _ascii(h, 4, 4)
        if sz == 1 and h.size() >= 16:
            sz = (_be32(h, 8) << 32) | _be32(h, 12)
        elif sz == 0:
            sz = size - pos
        if sz < 8 or pos + sz > size:
            f.close()
            return bad          # truncated file
        if typ == "moov" and sz <= MAX_MOOV:
            f.seek(pos)
            moov = f.get_buffer(sz)
        elif typ == "mdat":
            has_data = true
        pos += sz
    f.close()
    if moov.is_empty() or not has_data:
        return bad
    var st := {}
    _mp4_walk(moov, 0, moov.size(), [], st)
    if not st.has("v_cc") or int(st["v_w"]) <= 0 or float(st["v_dur"]) <= 0.0:
        return bad
    return {"ok": true, "codec": st["v_cc"], "duration": st["v_dur"], "w": st["v_w"], "h": st["v_h"]}

static func _probe_mp4(f: FileAccess, size: int) -> Dictionary:
    var r := _res()
    r["size"] = size
    var pos := 0
    var moov_off := -1
    var moov_len := 0
    var guard := 0
    var brand := ""
    while pos + 8 <= size and guard < 4096:
        guard += 1
        f.seek(pos)
        var h := f.get_buffer(16)
        if h.size() < 8:
            break
        var sz: int = _be32(h, 0)
        var typ := _ascii(h, 4, 4)
        var hl := 8
        if sz == 1 and h.size() >= 16:
            sz = (_be32(h, 8) << 32) | _be32(h, 12)
            hl = 16
        elif sz == 0:
            sz = size - pos
        if typ == "ftyp" and h.size() >= 12:
            brand = _ascii(h, 8, 4)
        if sz < hl:
            break
        if typ == "moov":
            moov_off = pos
            moov_len = sz
            break
        pos += sz
    if moov_off < 0:
        return _fail("corrupt")
    if moov_len > MAX_MOOV or moov_off + moov_len > size:
        return _fail("corrupt")
    f.seek(moov_off)
    var mb := f.get_buffer(moov_len)
    var st := {}
    _mp4_walk(mb, 0, mb.size(), [], st)
    if not st.has("fourcc"):
        return _fail("corrupt")
    var cc: int = st["fourcc"]
    var ts: int = st.get("a_ts", 0)
    var dur := 0.0
    if ts > 0 and int(st.get("a_dur", 0)) > 0:
        dur = float(st["a_dur"]) / float(ts)
    elif int(st.get("mv_ts", 0)) > 0:
        dur = float(st.get("mv_dur", 0)) / float(st["mv_ts"])
    r["title"] = st.get("title", "")
    r["artist"] = st.get("artist", "")
    r["album"] = st.get("album", "")
    r["duration"] = dur
    r["sample_rate"] = st.get("a_rate", 0)
    r["channels"] = st.get("a_ch", 0)
    r["bits"] = st.get("a_bits", 0)
    var container := "MP4/M4A"
    var codec := _ascii(PackedByteArray([(cc >> 24) & 255, (cc >> 16) & 255, (cc >> 8) & 255, cc & 255]), 0, 4)
    if cc == MP4A:
        var oti: int = st.get("oti", 0)
        var aot: int = st.get("aot", 0)
        if oti == 0x40 or (oti >= 0x66 and oti <= 0x68):
            codec = "AAC"
            if aot == 2:
                codec = "AAC-LC"
            elif aot == 5:
                codec = "HE-AAC"
            elif aot == 29:
                codec = "HE-AACv2"
            elif aot == 42:
                codec = "xHE-AAC (USAC)"
        elif oti == 0x69 or oti == 0x6B:
            codec = "MP3 in MP4"
        else:
            codec = "MPEG-4 audio (0x%X)" % oti
    elif cc == ALAC:
        codec = "ALAC"
        if st.has("alac_rate"):
            r["sample_rate"] = st["alac_rate"]
            r["channels"] = st["alac_ch"]
            r["bits"] = st["alac_bits"]
    elif codec == "Opus":
        codec = "Opus"
    elif codec == "fLaC":
        codec = "FLAC in MP4"
    elif codec == "ac-3" or codec == "ec-3":
        codec = "Dolby Digital"
    if brand == "qt  ":
        container = "QuickTime"
    r["bitrate"] = int(st.get("avg_br", 0))
    if r["bitrate"] == 0 and dur > 0.0:
        r["bitrate"] = int(float(size) * 8.0 / dur)
    if dur <= 0.0:
        return _fail("corrupt")
    return _unsupported(_ok(r), container, codec, "unsupported_codec")

## ---- Matroska / WebM ----------------------------------------------------------------------
## Returns [value, byte length] of an EBML variable-size integer; length 0 = malformed.
static func _vint(b: PackedByteArray, p: int, keep_marker: bool) -> Array:
    if p >= b.size() or b[p] == 0:
        return [0, 0]
    var mask := 0x80
    var ln := 1
    while (b[p] & mask) == 0:
        mask = mask >> 1
        ln += 1
    if p + ln > b.size():
        return [0, 0]
    var v: int = b[p] if keep_marker else b[p] & (mask - 1)
    for i in range(1, ln):
        v = (v << 8) | b[p + i]
    return [v, ln]

## DYM cannot play this container; this only finds out what is inside so the message can say so.
static func _probe_mkv(f: FileAccess, size: int) -> Dictionary:
    f.seek(0)
    var b := f.get_buffer(mini(size, 524288))
    var audio := ""
    var video := false
    var p := 0
    var guard := 0
    while p < b.size() and guard < 4000:
        guard += 1
        var id := _vint(b, p, true)
        if id[1] == 0:
            break
        p += id[1]
        var sz := _vint(b, p, false)
        if sz[1] == 0:
            break
        p += sz[1]
        var tag: int = id[0]
        if tag == 0x18538067 or tag == 0x1654AE6B or tag == 0xAE:
            continue                      # Segment, Tracks, TrackEntry: look inside
        if tag == 0x1F43B675:
            break                         # first Cluster: the headers are over
        if tag == 0x86 and p + sz[0] <= b.size():
            var codec := _trim(b.slice(p, p + sz[0])).get_string_from_ascii()
            var kind := _ascii(b, p, 2)
            if kind == "V_":
                video = true
            elif kind == "A_" and audio == "":
                var names := {"A_OPUS": "Opus", "A_VORBIS": "Vorbis", "A_AAC": "AAC", "A_FLAC": "FLAC", "A_MPEG/L3": "MP3"}
                audio = names.get(codec, codec)
        p += sz[0]
    var r := _unsupported(_ok(_res()), "Matroska/WebM", audio if audio != "" else "?", "unsupported_format")
    r["size"] = size
    r["video"] = video
    return r

## ---- entry point -------------------------------------------------------------------------
static func probe(path: String) -> Dictionary:
    var f := FileAccess.open(path, FileAccess.READ)
    if f == null:
        return _fail("open")
    var size: int = f.get_length()
    if size == 0:
        f.close()
        return _fail("empty")
    if size < 12:
        f.close()
        return _fail("not_audio")
    var tags := id3v2(f, 0)
    var base: int = tags["size"]
    f.seek(base)
    var head := f.get_buffer(16)
    var r := {}
    var magic := ""
    if head.size() >= 12:
        magic = _ascii(head, 0, 4)
    if magic == "fLaC":
        var info := FlacDecoder.read_info(path)
        r = _res()
        r["size"] = size
        if not info["ok"]:
            r["error"] = "corrupt" if info["error"] != "open" else "open"
            f.close()
            return r
        r["ok"] = true
        r["container"] = "FLAC"
        r["codec"] = "FLAC"
        r["sample_rate"] = info["rate"]
        r["channels"] = info["channels"]
        r["bits"] = info["bits"]
        r["duration"] = info["duration"]
        r["title"] = info["title"]
        r["artist"] = info["artist"]
        r["album"] = info["album"]
        if float(info["duration"]) > 0.0:
            r["bitrate"] = int(float(size) * 8.0 / float(info["duration"]))
        if int(info["channels"]) > 2:
            r["reason"] = "channels"
        else:
            r["supported"] = true
            r["ext"] = "flac"
            r["mode"] = "convert"
    elif (magic == "RIFF" or magic == "RF64") and _ascii(head, 8, 4) == "WAVE":
        r = _probe_wav(f, size)
    elif magic == "FORM" and (_ascii(head, 8, 4) == "AIFF" or _ascii(head, 8, 4) == "AIFC"):
        r = _probe_aiff(f, size, _ascii(head, 8, 4) == "AIFC")
    elif magic == "OggS":
        r = _probe_ogg(f, size)
    elif head.size() >= 12 and (_ascii(head, 4, 4) == "ftyp" or _ascii(head, 4, 4) == "moov" or _ascii(head, 4, 4) == "mdat" or _ascii(head, 4, 4) == "free"):
        r = _probe_mp4(f, size)
    elif head.size() >= 4 and head[0] == 0xFF and (head[1] & 0xF6) == 0xF0:
        r = _probe_adts(f, size, base, tags)
    elif magic == "MAC ":
        r = _unsupported(_ok(_res()), "Monkey's Audio", "APE", "unsupported_format")
    elif magic == "wvpk":
        r = _unsupported(_ok(_res()), "WavPack", "WavPack", "unsupported_format")
    elif magic == "caff":
        r = _unsupported(_ok(_res()), "Core Audio Format", "CAF", "unsupported_format")
    elif magic == "MThd":
        r = _unsupported(_ok(_res()), "MIDI", "MIDI", "unsupported_format")
    elif magic == "DSD ":
        r = _unsupported(_ok(_res()), "DSD (DSF)", "DSD", "unsupported_format")
    elif head.size() >= 4 and head[0] == 0x30 and head[1] == 0x26 and head[2] == 0xB2 and head[3] == 0x75:
        r = _unsupported(_ok(_res()), "ASF", "WMA", "unsupported_format")
    elif head.size() >= 4 and head[0] == 0x1A and head[1] == 0x45 and head[2] == 0xDF and head[3] == 0xA3:
        r = _probe_mkv(f, size)
    elif _ascii(head, 0, 5) == "#!AMR":
        r = _unsupported(_ok(_res()), "AMR", "AMR", "unsupported_format")
    else:
        r = _probe_mp3(f, size, base, tags)
    f.close()
    if r.get("ok", false) and str(r["title"]) == "":
        r["title"] = tags["title"]
    if r.get("ok", false) and str(r["artist"]) == "":
        r["artist"] = tags["artist"]
    if r.get("ok", false) and str(r["album"]) == "":
        r["album"] = tags["album"]
    return r
