class_name MediaStore
extends RefCounted
## Private copies of the images / videos used by level events (user://media, named by content hash,
## so importing the same file twice stores it once). Images are downscaled to save memory.

const DIR := "user://media/"
const MAX_IMAGE_SIDE := 1600
const MAX_VIDEO_BYTES := 250 * 1024 * 1024

## Coroutine. kind: "image" | "video". Returns {"ok", "path", "error": translated message}.
static func import_file(tree: SceneTree, uri: String, kind: String) -> Dictionary:
    DirAccess.make_dir_recursive_absolute(DIR)
    var src := FileAccess.open(uri, FileAccess.READ)
    if src == null:
        return {"ok": false, "path": "", "error": I18n.t("err.open", [error_string(FileAccess.get_open_error())])}
    var part := DIR + ".part_%d" % Time.get_ticks_usec()
    var dst := FileAccess.open(part, FileAccess.WRITE)
    if dst == null:
        return {"ok": false, "path": "", "error": I18n.t("err.disk_full")}
    var hc := HashingContext.new()
    hc.start(HashingContext.HASH_SHA256)
    var head := PackedByteArray()
    var done := 0
    while true:
        var chunk := src.get_buffer(1048576)
        if chunk.is_empty():
            break
        if head.is_empty():
            head = chunk.slice(0, 8192)
        dst.store_buffer(chunk)
        hc.update(chunk)
        done += chunk.size()
        if done > MAX_VIDEO_BYTES or dst.get_error() != OK:
            break
        await tree.process_frame
    src.close()
    dst.close()
    var sha := hc.finish().hex_encode().left(24)
    var fail := ""
    var out := ""
    if done == 0:
        fail = I18n.t("err.empty")
    elif done > MAX_VIDEO_BYTES:
        fail = I18n.t("err.media_too_big")
    elif kind == "video":
        var vk := MediaProbe.video_kind(head)
        if vk != "ogv":
            fail = I18n.t("err.video_format", [vk.to_upper() if vk != "unknown" else "?"])
        else:
            out = DIR + sha + ".ogv"
            DirAccess.rename_absolute(part, out)
    else:
        var ext := MediaProbe.image_ext(head)
        if ext == "":
            fail = I18n.t("err.image_format")
        else:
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
                fail = I18n.t("err.image_format")
            else:
                var side := maxi(img.get_width(), img.get_height())
                if side > MAX_IMAGE_SIDE:
                    var k := float(MAX_IMAGE_SIDE) / float(side)
                    img.resize(maxi(int(img.get_width() * k), 1), maxi(int(img.get_height() * k), 1), Image.INTERPOLATE_LANCZOS)
                out = DIR + sha + (".jpg" if ext == "jpg" else ".png")
                var saved := img.save_jpg(out, 0.92) if ext == "jpg" else img.save_png(out)
                if saved != OK:
                    fail = I18n.t("err.disk_full")
    if FileAccess.file_exists(part):
        DirAccess.remove_absolute(part)
    if fail != "":
        return {"ok": false, "path": "", "error": fail}
    return {"ok": true, "path": out, "error": ""}

static func assets_of(level: Dictionary) -> Array:
    var out: Array = []
    for e in level.get("events", []):
        var p := str(e.get("asset", ""))
        if p != "" and not out.has(p):
            out.append(p)
    return out

## Deletes a removed level's media unless another level still uses it.
static func release(level: Dictionary, others: Array) -> void:
    var keep := {}
    for l in others:
        for p in assets_of(l):
            keep[p] = true
    for p in assets_of(level):
        if not keep.has(p) and p.begins_with(DIR):
            DirAccess.remove_absolute(p)
