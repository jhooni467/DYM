class_name WavIO
extends RefCounted
## WAV helpers and PCM -> 16-bit conversion (portable subset, unit-tested against ffmpeg).
## Godot's AudioStreamWAV only plays 8/16-bit PCM (and IMA-ADPCM / QOA), so 24/32-bit integer and
## float WAV/AIFF are converted to 16-bit PCM WAV in the cache, streamed in blocks (bounded RAM).
## Conversion rule: rounding to nearest, clamped. Sample rate and channel count are preserved.

const BLOCK_FRAMES := 32768

static func idiv(a: int, b: int) -> int:
    return int(floorf(float(a) / float(b)))

static func header(rate: int, ch: int, data_len: int) -> PackedByteArray:
    var h := PackedByteArray()
    h.resize(44)
    h[0] = 0x52
    h[1] = 0x49
    h[2] = 0x46
    h[3] = 0x46
    h.encode_u32(4, 36 + data_len)
    h[8] = 0x57
    h[9] = 0x41
    h[10] = 0x56
    h[11] = 0x45
    h[12] = 0x66
    h[13] = 0x6D
    h[14] = 0x74
    h[15] = 0x20
    h.encode_u32(16, 16)
    h.encode_u16(20, 1)
    h.encode_u16(22, ch)
    h.encode_u32(24, rate)
    h.encode_u32(28, rate * ch * 2)
    h.encode_u16(32, ch * 2)
    h.encode_u16(34, 16)
    h[36] = 0x64
    h[37] = 0x61
    h[38] = 0x74
    h[39] = 0x61
    h.encode_u32(40, data_len)
    return h

static func clamp16(v: int) -> int:
    if v > 32767:
        return 32767
    if v < -32768:
        return -32768
    return v

static func to16(v: float) -> int:
    return clamp16(int(floorf(v * 32768.0 + 0.5)))

## fmt: {data_off, data_len, channels, rate, bits, kind: "int"|"float", be: bool, unsigned8: bool}
## Returns {"ok": bool, "error": code, "frames": int}. job: {"cancel": bool, "progress": 0..1000}
static func convert(path: String, out_path: String, fmt: Dictionary, job: Dictionary) -> Dictionary:
    var fin := FileAccess.open(path, FileAccess.READ)
    if fin == null:
        return {"ok": false, "error": "open", "frames": 0}
    var fout := FileAccess.open(out_path, FileAccess.WRITE)
    if fout == null:
        fin.close()
        return {"ok": false, "error": "write", "frames": 0}
    var ch: int = fmt["channels"]
    var bits: int = fmt["bits"]
    var bps: int = idiv(bits, 8)
    var be: bool = fmt["be"]
    var is_float: bool = fmt["kind"] == "float"
    var frame_bytes: int = bps * ch
    var total_frames: int = idiv(int(fmt["data_len"]), frame_bytes)
    fout.store_buffer(header(int(fmt["rate"]), ch, 0))
    fin.seek(int(fmt["data_off"]))
    var done := 0
    while done < total_frames:
        if job.get("cancel", false):
            fin.close()
            fout.close()
            return {"ok": false, "error": "cancelled", "frames": done}
        var n: int = mini(BLOCK_FRAMES, total_frames - done)
        var raw := fin.get_buffer(n * frame_bytes)
        if raw.size() < n * frame_bytes:
            fin.close()
            fout.close()
            return {"ok": false, "error": "truncated", "frames": done}
        var out := PackedByteArray()
        out.resize(n * ch * 2)
        var cnt: int = n * ch
        for i in range(cnt):
            var o: int = i * bps
            var v := 0
            if is_float:
                if bits == 32:
                    if be:
                        var tmp := PackedByteArray()
                        tmp.resize(4)
                        tmp[0] = raw[o + 3]
                        tmp[1] = raw[o + 2]
                        tmp[2] = raw[o + 1]
                        tmp[3] = raw[o]
                        v = to16(tmp.decode_float(0))
                    else:
                        v = to16(raw.decode_float(o))
                else:
                    v = to16(raw.decode_double(o))
            elif bits == 16:
                if be:
                    v = (raw[o] << 8) | raw[o + 1]
                else:
                    v = raw[o] | (raw[o + 1] << 8)
                if v >= 32768:
                    v -= 65536
            elif bits == 8:
                if fmt["unsigned8"]:
                    v = (raw[o] - 128) << 8
                else:
                    v = raw[o]
                    if v >= 128:
                        v -= 256
                    v = v << 8
            elif bits == 24:
                if be:
                    v = (raw[o] << 16) | (raw[o + 1] << 8) | raw[o + 2]
                else:
                    v = raw[o] | (raw[o + 1] << 8) | (raw[o + 2] << 16)
                if v >= 8388608:
                    v -= 16777216
                v = clamp16((v + 128) >> 8)
            elif bits == 32:
                if be:
                    v = (raw[o] << 24) | (raw[o + 1] << 16) | (raw[o + 2] << 8) | raw[o + 3]
                else:
                    v = raw[o] | (raw[o + 1] << 8) | (raw[o + 2] << 16) | (raw[o + 3] << 24)
                if v >= 2147483648:
                    v -= 4294967296
                v = clamp16((v + 32768) >> 16)
            out.encode_s16(i * 2, v)
        fout.store_buffer(out)
        done += n
        job["progress"] = idiv(done * 1000, maxi(total_frames, 1))
    fout.seek(0)
    fout.store_buffer(header(int(fmt["rate"]), ch, total_frames * ch * 2))
    fin.close()
    fout.close()
    return {"ok": true, "error": "", "frames": total_frames}
