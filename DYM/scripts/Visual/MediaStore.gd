class_name MediaStore
extends RefCounted
## Private copies of the media used by level events (user://media, named by content hash).
##   image  -> <hash>.png / .jpg (downscaled to 1600 px)
##   OGV    -> <hash>.ogv (played by Godot, muted)
##   MP4    -> <hash>.frames/ (JPEG frames made by Android's decoder, see VideoFrames)
##   GIF    -> <hash>.frames/ (PNG frames made by GifDecoder)
## A frames folder holds meta.json {times, length, w, h, ext}.

const DIR := "user://media/"
const MAX_IMAGE_SIDE := 1600
const MAX_BYTES := 250 * 1024 * 1024
const MAX_GIF_FRAMES := 300

## Coroutine. ctl (shared with the progress dialog): {"cancel": bool, "progress": 0..1, "stage": key}.
## Returns {"ok", "path", "media": "image"|"video"|"gif", "error": message, "note": message}.
static func import_file(tree: SceneTree, uri: String, ctl: Dictionary) -> Dictionary:
    DirAccess.make_dir_recursive_absolute(DIR)
    ctl["stage"] = "copy"
    ctl["progress"] = 0.0
    var src := FileAccess.open(uri, FileAccess.READ)
    if src == null:
        return _fail(I18n.t("err.open", [error_string(FileAccess.get_open_error())]))
    var part := DIR + ".part_%d" % Time.get_ticks_usec()
    var dst := FileAccess.open(part, FileAccess.WRITE)
    if dst == null:
        return _fail(I18n.t("err.disk_full"))
    var total := src.get_length()
    var hc := HashingContext.new()
    hc.start(HashingContext.HASH_SHA256)
    var head := PackedByteArray()
    var done := 0
    while not ctl.get("cancel", false):
        var chunk := src.get_buffer(1048576)
        if chunk.is_empty():
            break
        if head.is_empty():
            head = chunk.slice(0, 8192)
        dst.store_buffer(chunk)
        hc.update(chunk)
        done += chunk.size()
        ctl["progress"] = float(done) / float(maxi(total, done))
        if done > MAX_BYTES or dst.get_error() != OK:
            break
        await tree.process_frame
    src.close()
    dst.close()
    var sha := hc.finish().hex_encode().left(24)
    var res: Dictionary
    if ctl.get("cancel", false):
        res = _fail("")
    elif done == 0:
        res = _fail(I18n.t("err.empty"))
    elif done > MAX_BYTES:
        res = _fail(I18n.t("err.media_too_big"))
    elif MediaProbe.image_ext(head) != "":
        res = _image(part, sha, MediaProbe.image_ext(head))
    elif MediaProbe.is_gif(head):
        res = await _gif(tree, part, sha, ctl)
    else:
        var kind := MediaProbe.video_kind(head)
        if kind == "ogv":
            var out := DIR + sha + ".ogv"
            DirAccess.rename_absolute(part, out)
            res = _ok(out, "video")
        elif kind == "mp4":
            res = await _mp4(tree, part, sha, ctl)
        elif kind == "webm":
            res = _fail(I18n.t("err.video_format", ["WEBM"]))
        else:
            res = _fail(I18n.t("err.media_format"))
    if FileAccess.file_exists(part):
        DirAccess.remove_absolute(part)
    if ctl.get("cancel", false):
        return _fail("")
    return res

static func _fail(msg: String) -> Dictionary:
    return {"ok": false, "path": "", "media": "", "error": msg, "note": ""}

static func _ok(path: String, media: String, note: String = "") -> Dictionary:
    return {"ok": true, "path": path, "media": media, "error": "", "note": note}

static func _image(part: String, sha: String, ext: String) -> Dictionary:
    var bytes := FileAccess.get_file_as_bytes(part)
    var img := Image.new()
    var code := OK
    if ext == "png":
        code = img.load_png_from_buffer(bytes)
    elif ext == "jpg":
        code = img.load_jpg_from_buffer(bytes)
    else:
        code = img.load_webp_from_buffer(bytes)
    if code != OK or img.is_empty():
        return _fail(I18n.t("err.image_format"))
    _shrink(img, MAX_IMAGE_SIDE)
    var out := DIR + sha + (".jpg" if ext == "jpg" else ".png")
    var saved := img.save_jpg(out, 0.92) if ext == "jpg" else img.save_png(out)
    if saved != OK:
        return _fail(I18n.t("err.disk_full"))
    return _ok(out, "image")

static func _shrink(img: Image, side: int) -> void:
    var big := maxi(img.get_width(), img.get_height())
    if big > side:
        var k := float(side) / float(big)
        img.resize(maxi(int(img.get_width() * k), 1), maxi(int(img.get_height() * k), 1), Image.INTERPOLATE_BILINEAR)

static func _write_meta(dir: String, meta: Dictionary) -> bool:
    var f := FileAccess.open(dir + "/meta.json", FileAccess.WRITE)
    if f == null:
        return false
    f.store_string(JSON.stringify(meta))
    f.close()
    return true

static func _mp4(tree: SceneTree, part: String, sha: String, ctl: Dictionary) -> Dictionary:
    var info := AudioProbe.video_info(part)
    if not info["ok"]:
        return _fail(I18n.t("err.video_corrupt"))
    if not VideoFrames.available():
        return _fail(I18n.t("err.mp4_device"))
    var out := DIR + sha + ".frames"
    if FileAccess.file_exists(out + "/meta.json"):
        return _ok(out, "video")
    remove_dir(out)
    DirAccess.make_dir_recursive_absolute(out)
    ctl["stage"] = "frames"
    ctl["progress"] = 0.0
    var res: Dictionary = await VideoFrames.extract(tree, part, out, float(info["duration"]), ctl)
    if not res["ok"]:
        remove_dir(out)
        return _fail(I18n.t("err.video_decode", [str(info["codec"])]))
    var times: Array = []
    for i in int(res["count"]):
        times.append(float(i) / VideoFrames.FPS)
    if not _write_meta(out, {"times": times, "length": float(res["count"]) / VideoFrames.FPS, "w": res["w"], "h": res["h"], "ext": "jpg"}):
        remove_dir(out)
        return _fail(I18n.t("err.disk_full"))
    var note := I18n.t("media.trimmed", [int(VideoFrames.MAX_SECONDS)]) if float(info["duration"]) > VideoFrames.MAX_SECONDS else ""
    return _ok(out, "video", note)

## Worker thread: decode and write the frames. Returns {"ok", "times", "length", "w", "h"}.
static func _gif_worker(part: String, out: String, ctl: Dictionary) -> Dictionary:
    var dec := GifDecoder.new()
    if not dec.open(FileAccess.get_file_as_bytes(part)):
        return {"ok": false}
    var times: Array = []
    var at := 0.0
    var size := Vector2i(dec.w, dec.h)
    while times.size() < MAX_GIF_FRAMES and not ctl.get("cancel", false):
        var r := dec.next()
        if r["done"]:
            break
        var img := Image.create_from_data(dec.w, dec.h, false, Image.FORMAT_RGBA8, r["rgba"])
        _shrink(img, VideoFrames.MAX_SIDE)
        size = img.get_size()
        if img.save_png("%s/%05d.png" % [out, times.size()]) != OK:
            return {"ok": false}
        times.append(at)
        at += float(r["delay"])
        ctl["progress"] = minf(float(dec.pos) / float(maxi(dec.data.size(), 1)), 1.0)
    return {"ok": dec.error == "" and not times.is_empty(), "times": times, "length": at, "w": size.x, "h": size.y}

static func _gif(tree: SceneTree, part: String, sha: String, ctl: Dictionary) -> Dictionary:
    var out := DIR + sha + ".frames"
    if FileAccess.file_exists(out + "/meta.json"):
        return _ok(out, "gif")
    remove_dir(out)
    DirAccess.make_dir_recursive_absolute(out)
    ctl["stage"] = "frames"
    var th := Thread.new()
    th.start(_gif_worker.bind(part, out, ctl))
    while th.is_alive():
        await tree.process_frame
    var res: Dictionary = th.wait_to_finish()
    if not res["ok"] or ctl.get("cancel", false):
        remove_dir(out)
        return _fail(I18n.t("err.gif_bad"))
    if not _write_meta(out, {"times": res["times"], "length": res["length"], "w": res["w"], "h": res["h"], "ext": "png"}):
        remove_dir(out)
        return _fail(I18n.t("err.disk_full"))
    return _ok(out, "gif")

static func remove_dir(path: String) -> void:
    if not DirAccess.dir_exists_absolute(path):
        return
    for f in DirAccess.get_files_at(path):
        DirAccess.remove_absolute(path + "/" + f)
    DirAccess.remove_absolute(path)

static func assets_of(level: Dictionary) -> Array:
    var out: Array = []
    for e in level.get("events", []):
        var p := str(e.get("asset", ""))
        if p != "" and not out.has(p):
            out.append(p)
    return out

static func remove_asset(path: String) -> void:
    if not path.begins_with(DIR):
        return
    if path.ends_with(".frames"):
        remove_dir(path)
    else:
        DirAccess.remove_absolute(path)

## Deletes a removed level's media unless another level still uses it.
static func release(level: Dictionary, others: Array) -> void:
    var keep := {}
    for l in others:
        for p in assets_of(l):
            keep[p] = true
    for p in assets_of(level):
        if not keep.has(p):
            remove_asset(p)

static func clear_all() -> void:
    for d in DirAccess.get_directories_at(DIR):
        remove_dir(DIR + d)
    for f in DirAccess.get_files_at(DIR):
        DirAccess.remove_absolute(DIR + f)
