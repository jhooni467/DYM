extends Node
## Local level + song storage (user://levels, user://songs).

const LV_DIR := "user://levels/"
const SONG_DIR := "user://songs/"
var levels: Array = []

func _ready() -> void:
    DirAccess.make_dir_recursive_absolute(LV_DIR)
    DirAccess.make_dir_recursive_absolute(SONG_DIR)
    DirAccess.make_dir_recursive_absolute(AudioLoader.CACHE_DIR)
    cleanup_temp()
    reload()

func reload() -> void:
    levels.clear()
    for f in DirAccess.get_files_at(LV_DIR):
        if not f.ends_with(".json"):
            continue
        var d = JSON.parse_string(FileAccess.get_file_as_string(LV_DIR + f))
        if d is Dictionary and d.has("id") and d.has("notes") and d.has("song"):
            for n in d["notes"]:
                n["k"] = int(n.get("k", 0))
                n["t"] = float(n.get("t", 0.0))
                n["l"] = float(n.get("l", 0.0))
            levels.append(d)

func new_level(lname: String, song: Dictionary) -> Dictionary:
    var now := Time.get_unix_time_from_system()
    return {"id": "lv%d_%d" % [int(now), randi() % 100000], "name": lname, "song": song,
        "bpm": 120.0, "offset": 0.0, "notes": [], "diff": 1, "skin": "", "fav": false,
        "created": now, "edited": now, "opened": 0.0, "best": null, "pack": "tiles", "version": 1}

func get_level(id: String) -> Variant:
    for l in levels:
        if l["id"] == id:
            return l
    return null

func save_level(l: Dictionary, touch: bool = true) -> bool:
    if touch:
        l["edited"] = Time.get_unix_time_from_system()
    l["diff"] = difficulty(l)
    var path: String = LV_DIR + str(l["id"]) + ".json"
    var f := FileAccess.open(path + ".tmp", FileAccess.WRITE)
    if f == null:
        return false
    f.store_string(JSON.stringify(l))
    f.close()
    DirAccess.rename_absolute(path + ".tmp", path)
    if get_level(str(l["id"])) == null:
        levels.append(l)
    return true

func delete_level(id: String) -> void:
    var l: Variant = get_level(id)
    if l == null:
        return
    levels.erase(l)
    DirAccess.remove_absolute(LV_DIR + id + ".json")
    MediaStore.release(l, levels)
    var file: String = l["song"]["file"]
    for o in levels:
        if o["song"]["file"] == file:
            return
    if Music._cache_path == file:
        Music.unload()
    _remove_song_files(l["song"])

func delete_all() -> void:
    for f in DirAccess.get_files_at(LV_DIR):
        DirAccess.remove_absolute(LV_DIR + f)
    for f in DirAccess.get_files_at(SONG_DIR):
        DirAccess.remove_absolute(SONG_DIR + f)
    for f in DirAccess.get_files_at(AudioLoader.CACHE_DIR):
        DirAccess.remove_absolute(AudioLoader.CACHE_DIR + f)
    for f in DirAccess.get_files_at(MediaStore.DIR):
        DirAccess.remove_absolute(MediaStore.DIR + f)
    levels.clear()

func difficulty(l: Dictionary) -> int:
    var dur: float = maxf(float(l["song"].get("duration", 60.0)), 10.0)
    var nps: float = float(l["notes"].size()) / dur
    if nps < 1.0: return 1
    if nps < 2.0: return 2
    if nps < 3.5: return 3
    if nps < 5.0: return 4
    return 5

const MAX_BYTES := 1024 * 1024 * 1024
const COPY_CHUNK := 1048576
const DRAFT := "user://draft.json"
const LOG := "user://import.log"

func _log(msg: String) -> void:
    var f: FileAccess
    if FileAccess.file_exists(LOG) and FileAccess.get_file_as_bytes(LOG).size() < 65536:
        f = FileAccess.open(LOG, FileAccess.READ_WRITE)
        if f != null:
            f.seek_end()
    else:
        f = FileAccess.open(LOG, FileAccess.WRITE)
    if f != null:
        f.store_line("%s  %s" % [Time.get_datetime_string_from_system(), msg])
        f.close()

func _fail(msg: String) -> Dictionary:
    _log("FAIL: " + msg)
    return {"ok": false, "error": msg}

## File name for display. SAF URIs often only contain an opaque id; return "" then.
func display_name(uri: String) -> String:
    var n := uri.uri_decode().get_file()
    if n.get_extension() == "" or n.length() < 3:
        return ""
    return n

## Removes half-written files left by a crash / killed import.
func cleanup_temp() -> void:
    for f in DirAccess.get_files_at(SONG_DIR):
        if f.begins_with(".part_"):
            DirAccess.remove_absolute(SONG_DIR + f)
    for f in DirAccess.get_files_at(AudioLoader.CACHE_DIR):
        if f.ends_with(".tmp"):
            DirAccess.remove_absolute(AudioLoader.CACHE_DIR + f)

## Finds an already imported song with identical content (SHA-256), so importing the same file
## twice reuses the stored copy instead of filling the phone.
func find_song_by_hash(sha: String) -> Dictionary:
    if sha == "":
        return {}
    for l in levels:
        var s: Dictionary = l["song"]
        if str(s.get("sha", "")) == sha and FileAccess.file_exists(str(s.get("file", ""))):
            return s
    var d := load_draft()
    if not d.is_empty() and str(d["song"].get("sha", "")) == sha:
        return d["song"]
    return {}

func _sha_of_file(path: String) -> String:
    return FileAccess.get_sha256(path)

## Import pipeline (coroutine - `await` it). `ctl` is shared with the UI:
##   ctl["cancel"] = true      cancels at the next step and removes every temporary file
##   ctl["stage"]  = "copy" | "analyze" | "decode" | "verify"
##   ctl["progress"] = 0..1    (-1 = unknown)
## Steps: copy (chunked, hashed, content:// safe) -> probe real codec -> duplicate check -> decode /
## convert on a Thread when needed -> verify the result plays -> atomically move into place.
func import_song(uri: String, ctl: Dictionary) -> Dictionary:
    _log("import " + uri.left(200))
    ctl["stage"] = "copy"
    ctl["progress"] = -1.0
    var tag := "%d_%d" % [int(Time.get_unix_time_from_system()), randi() % 100000]
    var part := SONG_DIR + ".part_" + tag
    var src := FileAccess.open(uri, FileAccess.READ)
    if src == null:
        return _fail(I18n.t("err.open", [error_string(FileAccess.get_open_error())]))
    var dst := FileAccess.open(part, FileAccess.WRITE)
    if dst == null:
        src.close()
        return _fail(I18n.t("err.disk_full"))
    var total: int = src.get_length()
    var hc := HashingContext.new()
    hc.start(HashingContext.HASH_SHA256)
    var done := 0
    var chunks := 0
    while true:
        var chunk := src.get_buffer(COPY_CHUNK)
        if chunk.is_empty():
            break
        dst.store_buffer(chunk)
        if dst.get_error() != OK:
            src.close()
            dst.close()
            DirAccess.remove_absolute(part)
            return _fail(I18n.t("err.disk_full"))
        hc.update(chunk)
        done += chunk.size()
        chunks += 1
        if done > MAX_BYTES:
            src.close()
            dst.close()
            DirAccess.remove_absolute(part)
            return _fail(I18n.t("err.file_too_big"))
        if total > 0:
            ctl["progress"] = clampf(float(done) / float(total), 0.0, 1.0)
        if ctl.get("cancel", false):
            src.close()
            dst.close()
            DirAccess.remove_absolute(part)
            return {"ok": false, "error": "", "cancelled": true}
        if chunks % 2 == 0:
            await get_tree().process_frame
    src.close()
    dst.close()
    var sha := hc.finish().hex_encode()
    if done < 64:
        DirAccess.remove_absolute(part)
        return _fail(I18n.t("err.empty"))
    if total > 0 and done < total:
        DirAccess.remove_absolute(part)
        return _fail(I18n.t("err.incomplete"))

    ctl["stage"] = "analyze"
    ctl["progress"] = -1.0
    await get_tree().process_frame
    var p := AudioProbe.probe(part)
    if not p["ok"]:
        DirAccess.remove_absolute(part)
        return _fail(_probe_error(str(p["error"])))
    if not p["supported"]:
        DirAccess.remove_absolute(part)
        var shown := display_name(uri)     # name the file: its extension may not match the content
        return _fail(("%s\n" % shown if shown != "" else "") + AudioLoader.unsupported_message(p))
    var dup := find_song_by_hash(sha)
    if not dup.is_empty():
        DirAccess.remove_absolute(part)
        _log("duplicate of " + str(dup["file"]))
        return {"ok": true, "song": dup, "duplicate": true}
    var mode := str(p["mode"])
    var frames_bytes: int = int(float(p["duration"]) * float(p["sample_rate"])) * int(p["channels"]) * 2
    if (mode == "convert" or str(p["ext"]) == "wav") and frames_bytes > AudioLoader.MAX_PCM_BYTES:
        DirAccess.remove_absolute(part)
        return _fail(I18n.t("err.too_long"))

    var ext := str(p["ext"])
    var final_path := "%ss%s.%s" % [SONG_DIR, tag, ext]
    var song := {"file": final_path, "orig_name": "", "ext": ext, "mode": mode, "fmt": p["fmt"], "sha": sha,
        "title": str(p["title"]), "artist": str(p["artist"]), "album": str(p["album"]),
        "duration": float(p["duration"]), "sample_rate": int(p["sample_rate"]), "channels": int(p["channels"]),
        "bits": int(p["bits"]), "bitrate": int(p["bitrate"]), "codec": str(p["codec"]), "container": str(p["container"]),
        "size": done}
    var cache := ""
    if mode == "convert":
        ctl["stage"] = "decode"
        ctl["progress"] = 0.0
        DirAccess.make_dir_recursive_absolute(AudioLoader.CACHE_DIR)
        cache = AudioLoader.cache_path_for(song)
        var tmp := cache + ".tmp"
        var job := {"cancel": false, "progress": 0}
        var th := Thread.new()
        th.start(AudioLoader.convert_file.bind(song, part, ext, tmp, job))
        while th.is_alive():
            job["cancel"] = bool(ctl.get("cancel", false))
            ctl["progress"] = float(job["progress"]) / 1000.0
            await get_tree().process_frame
        var res: Dictionary = th.wait_to_finish()
        if not res["ok"]:
            DirAccess.remove_absolute(part)
            DirAccess.remove_absolute(tmp)
            if str(res["error"]) == "cancelled":
                return {"ok": false, "error": "", "cancelled": true}
            return _fail(AudioLoader.error_for_code(str(res["error"])))
        DirAccess.rename_absolute(tmp, cache)
        song["pcm"] = cache
        song["duration"] = float(res["frames"]) / float(maxi(int(res["rate"]), 1))
        song["sample_rate"] = int(res["rate"])
    if ctl.get("cancel", false):
        DirAccess.remove_absolute(part)
        if cache != "":
            DirAccess.remove_absolute(cache)
        return {"ok": false, "error": "", "cancelled": true}

    ctl["stage"] = "verify"
    ctl["progress"] = -1.0
    await get_tree().process_frame
    if DirAccess.rename_absolute(part, final_path) != OK:
        DirAccess.remove_absolute(part)
        if cache != "":
            DirAccess.remove_absolute(cache)
        return _fail(I18n.t("err.disk_full"))
    var chk := AudioLoader.load_song_stream(song)
    if chk["stream"] == null:
        DirAccess.remove_absolute(final_path)
        if cache != "":
            DirAccess.remove_absolute(cache)
        return _fail(str(chk["error"]))
    var real_len: float = (chk["stream"] as AudioStream).get_length()
    if real_len > 0.0:
        song["duration"] = real_len
    var fname := display_name(uri)
    song["orig_name"] = fname if fname != "" else "audio." + ext
    if str(song["title"]) == "":
        song["title"] = fname.get_basename() if fname != "" else I18n.t("wizard.imported_song")
    _log("ok %s/%s %d bytes %.2fs %dHz %dch" % [song["container"], song["codec"], done, song["duration"], song["sample_rate"], song["channels"]])
    return {"ok": true, "song": song, "duplicate": false}

func _probe_error(code: String) -> String:
    match code:
        "open":
            return I18n.t("err.open", [""])
        "empty":
            return I18n.t("err.empty")
        "corrupt":
            return I18n.t("err.corrupt")
    return I18n.t("err.not_audio")

## Deletes a song's files unless a saved level still uses them (duplicate imports share one copy).
func discard_song(song: Dictionary) -> void:
    if song.has("file"):
        for l in levels:
            if str(l["song"].get("file", "")) == str(song["file"]):
                return
        if Music._cache_path == str(song["file"]):
            Music.unload()
        _remove_song_files(song)

func _remove_song_files(song: Dictionary) -> void:
    DirAccess.remove_absolute(str(song["file"]))
    var pcm := str(song.get("pcm", ""))
    if pcm != "":
        DirAccess.remove_absolute(pcm)

# ---- wizard draft (survives the app being killed while the system picker is open) ----
func save_draft(d: Dictionary) -> void:
    var f := FileAccess.open(DRAFT, FileAccess.WRITE)
    if f != null:
        f.store_string(JSON.stringify(d))
        f.close()

func load_draft() -> Dictionary:
    if not FileAccess.file_exists(DRAFT):
        return {}
    var d = JSON.parse_string(FileAccess.get_file_as_string(DRAFT))
    if d is Dictionary and d.has("song") and FileAccess.file_exists(str(d["song"].get("file", ""))):
        return d
    return {}

func clear_draft() -> void:
    if FileAccess.file_exists(DRAFT):
        DirAccess.remove_absolute(DRAFT)
