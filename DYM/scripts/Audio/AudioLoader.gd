class_name AudioLoader
extends RefCounted
## Turns an imported song (Store song dictionary) into a playable AudioStream.
##
## How each format reaches the speakers (decided by AudioProbe at import, stored in song["mode"]):
##   MP3, Ogg Vorbis ........ "direct": Godot's own decoders (compressed bytes in RAM).
##   16-bit PCM WAV ......... "direct": AudioStreamWAV from the file's data chunk.
##   FLAC, AIFF, 8/24/32-bit and float WAV ... "convert": decoded ONCE at import to a 16-bit PCM
##       WAV in user://cache/ (same sample rate and channels; the original file is kept untouched),
##       then played like a direct WAV. Cache hits cost one file read, never a re-decode.
## AAC, M4A (AAC/ALAC), Opus and other codecs are recognised and rejected with a clear message:
## they need a native decoder (see docs/NATIVE_DECODER_PLAN.md).

const CACHE_DIR := "user://cache/"
## Largest decoded PCM we keep in RAM (~19 min of 44.1 kHz stereo). Longer songs are refused at
## import with a clear message instead of risking an out-of-memory crash on low-end phones.
const MAX_PCM_BYTES := 200 * 1024 * 1024

static func cache_path_for(song: Dictionary) -> String:
    var key := str(song.get("sha", ""))
    if key == "":
        key = str(song["file"]).get_file().get_basename()
    return CACHE_DIR + key.left(24) + ".wav"

static func human_error(code: String, args: Array = []) -> String:
    var key := "err." + code
    return I18n.t(key, args)

## Message for an AudioProbe result that is not playable.
static func unsupported_message(p: Dictionary) -> String:
    var reason := str(p.get("reason", ""))
    if reason == "channels":
        return I18n.t("err.channels", [str(p.get("channels", 0))])
    if str(p.get("container", "")) == "Matroska/WebM":
        var key := "err.webm_video" if p.get("video", false) else "err.webm"
        return I18n.t(key, [str(p.get("codec", "?"))])
    if reason == "unsupported_format":
        return I18n.t("err.unsupported_format", [str(p.get("container", "?"))])
    return I18n.t("err.unsupported_codec", [str(p.get("codec", "?")), str(p.get("container", "?"))])

static func load_song_stream(song: Dictionary) -> Dictionary:
    var path := str(song.get("file", ""))
    if path == "" or not FileAccess.file_exists(path):
        return {"stream": null, "error": I18n.t("err.missing_file")}
    var ext := str(song.get("ext", path.get_extension().to_lower()))
    var mode := str(song.get("mode", ""))
    if mode == "":
        # Songs saved by DYM 0.1.x (mp3 / ogg / 16-bit wav only): classify them now.
        var p := AudioProbe.probe(path)
        if not p["ok"] or not p["supported"]:
            return {"stream": null, "error": I18n.t("err.invalid_audio")}
        song["mode"] = p["mode"]
        song["fmt"] = p["fmt"]
        ext = str(p["ext"])
        mode = str(p["mode"])
    if ext == "mp3":
        return _mp3(path)
    if ext == "ogg":
        return _ogg(path)
    if mode == "direct":
        var fm: Dictionary = song.get("fmt", {})
        return wav_stream(path, int(fm.get("data_off", 44)), int(fm.get("data_len", 0)), int(fm.get("rate", 44100)), int(fm.get("channels", 2)))
    var cache := str(song.get("pcm", cache_path_for(song)))
    if FileAccess.file_exists(cache):
        var c := load_cached_wav(cache)
        if c["stream"] != null:
            return c
        DirAccess.remove_absolute(cache)   # damaged cache: rebuild below
    return _rebuild(song, path, ext, cache)

static func _mp3(path: String) -> Dictionary:
    var b := FileAccess.get_file_as_bytes(path)
    if b.is_empty():
        return {"stream": null, "error": I18n.t("err.missing_file")}
    var s := AudioStreamMP3.new()
    s.data = b
    if s.get_length() <= 0.0:
        return {"stream": null, "error": I18n.t("err.mp3_bad")}
    return {"stream": s, "error": ""}

static func _ogg(path: String) -> Dictionary:
    var b := FileAccess.get_file_as_bytes(path)
    if b.is_empty():
        return {"stream": null, "error": I18n.t("err.missing_file")}
    var o := AudioStreamOggVorbis.load_from_buffer(b)
    if o == null or o.get_length() <= 0.0:
        return {"stream": null, "error": I18n.t("err.ogg_bad")}
    return {"stream": o, "error": ""}

## 16-bit PCM from a WAV file's data chunk (peak RAM = the PCM itself, no second copy).
static func wav_stream(path: String, data_off: int, data_len: int, rate: int, ch: int) -> Dictionary:
    var f := FileAccess.open(path, FileAccess.READ)
    if f == null:
        return {"stream": null, "error": I18n.t("err.open", [error_string(FileAccess.get_open_error())])}
    if data_len <= 0:
        data_len = f.get_length() - data_off
    if data_len > MAX_PCM_BYTES:
        f.close()
        return {"stream": null, "error": I18n.t("err.too_long")}
    f.seek(data_off)
    var data := f.get_buffer(data_len)
    f.close()
    if data.size() < 4 or data.size() < data_len:
        return {"stream": null, "error": I18n.t("err.incomplete")}
    var w := AudioStreamWAV.new()
    w.format = AudioStreamWAV.FORMAT_16_BITS
    w.mix_rate = rate
    w.stereo = ch == 2
    w.data = data
    return {"stream": w, "error": ""}

## Cache files are written by WavIO.header(): canonical 44-byte header, 16-bit PCM.
static func load_cached_wav(path: String) -> Dictionary:
    var f := FileAccess.open(path, FileAccess.READ)
    if f == null:
        return {"stream": null, "error": ""}
    var h := f.get_buffer(44)
    var total := f.get_length()
    f.close()
    if h.size() < 44 or h.slice(0, 4).get_string_from_ascii() != "RIFF" or h.slice(36, 40).get_string_from_ascii() != "data":
        return {"stream": null, "error": ""}
    var n := h.decode_u32(40)
    if n <= 0 or n + 44 != total:
        return {"stream": null, "error": ""}
    return wav_stream(path, 44, n, h.decode_u32(24), h.decode_u16(22))

## Blocking re-decode (only when the cache was deleted); the import path uses a Thread instead.
static func _rebuild(song: Dictionary, path: String, ext: String, cache: String) -> Dictionary:
    DirAccess.make_dir_recursive_absolute(CACHE_DIR)
    var tmp := cache + ".tmp"
    var res := convert_file(song, path, ext, tmp, {"cancel": false, "progress": 0})
    if not res["ok"]:
        DirAccess.remove_absolute(tmp)
        return {"stream": null, "error": error_for_code(str(res["error"]))}
    DirAccess.rename_absolute(tmp, cache)
    song["pcm"] = cache
    return load_cached_wav(cache)

## Decodes / converts `path` into a 16-bit WAV at `out`. Runs on a worker thread at import.
## Returns {"ok", "error": code, "frames", "rate", "channels"}.
static func convert_file(song: Dictionary, path: String, ext: String, out: String, job: Dictionary) -> Dictionary:
    if ext == "flac":
        var dec := FlacDecoder.new()
        return dec.run(path, out, job)
    var fm: Dictionary = song.get("fmt", {})
    var r := WavIO.convert(path, out, fm, job)
    r["rate"] = fm.get("rate", 0)
    r["channels"] = fm.get("channels", 0)
    return r

static func error_for_code(code: String) -> String:
    match code:
        "open":
            return I18n.t("err.open", [""])
        "not_flac", "corrupt", "crc":
            return I18n.t("err.corrupt")
        "truncated":
            return I18n.t("err.incomplete")
        "channels":
            return I18n.t("err.channels", ["3+"])
        "bits":
            return I18n.t("err.bits")
        "write":
            return I18n.t("err.disk_full")
        "cancelled":
            return I18n.t("err.cancelled")
    return I18n.t("err.decode_failed")
