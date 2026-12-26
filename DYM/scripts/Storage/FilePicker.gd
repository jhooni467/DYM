class_name FilePicker
extends Node
## Android: DisplayServer.file_dialog_show -> Storage Access Framework (ACTION_OPEN_DOCUMENT),
## no storage permission needed; returns a content:// URI (Store.import_song reads it with
## FileAccess and copies it into app storage). Two entry points:
##   pick(false)  audio filter ("audio/*" + extension list), what most people want
##   pick(true)   "browse all files": no filter, for providers/ROMs whose MIME mapping hides
##                a format (FLAC is often reported as application/octet-stream).
## Whatever is picked is identified by its header afterwards, never by name or MIME type.
## If the native dialog is unavailable, falls back to Godot's in-game FileDialog and asks for
## READ_MEDIA_AUDIO / READ_EXTERNAL_STORAGE first. Desktop: native FileDialog.

signal picked(path: String)
signal failed(message: String)

var _replies := 0
var _opened := false

const AUDIO_FILTER := "*.flac,*.wav,*.wave,*.mp3,*.ogg,*.oga,*.opus,*.aac,*.m4a,*.aif,*.aiff,*.aifc;Audio files;audio/*"

var _all := false
var _media := ""     # "" = audio, "image" or "video" (level visuals)

func pick(all_files: bool = false) -> void:
    _media = ""
    _open(all_files)

## kind: "image" | "video" | "gif" | "media" (any of them). The file is checked by its contents
## afterwards; "media" is unfiltered.
func pick_media(kind: String) -> void:
    _media = kind
    _open(kind == "media")

const MEDIA_FILTERS := {
    "image": "*.png,*.jpg,*.jpeg,*.webp;Images;image/*",
    "video": "*.mp4,*.ogv;Video;video/*",
    "gif": "*.gif;GIF;image/gif",
}

func _title() -> String:
    return I18n.t("picker.title") if _media == "" else I18n.t("picker." + _media)

func _open(all_files: bool) -> void:
    _opened = false
    _replies = 0
    _all = all_files
    if OS.get_name() == "Android":
        if DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE):
            var filter: String = AUDIO_FILTER if _media == "" else MEDIA_FILTERS.get(_media, "")
            var filters := PackedStringArray() if all_files else PackedStringArray([filter])
            var err := DisplayServer.file_dialog_show(_title(), "", "", false, DisplayServer.FILE_DIALOG_MODE_OPEN_FILE, filters, _native)
            if err == OK:
                return
        _android_fallback()
    else:
        _dialog(true)

func _native(ok: bool, paths: PackedStringArray, _idx: int) -> void:
    if ok and paths.size() > 0:
        _emit.call_deferred(paths[0])

func _emit(p: String) -> void:
    picked.emit(p)

func _has_perm() -> bool:
    var g := OS.get_granted_permissions()
    return "android.permission.READ_MEDIA_AUDIO" in g or "android.permission.READ_EXTERNAL_STORAGE" in g

func _android_fallback() -> void:
    if _has_perm():
        _dialog(false)
        return
    if not get_tree().on_request_permissions_result.is_connected(_on_perm):
        get_tree().on_request_permissions_result.connect(_on_perm)
    OS.request_permissions()

func _on_perm(_perm: String, _granted: bool) -> void:
    _replies += 1
    if _has_perm():
        if not _opened:
            _opened = true
            _dialog(false)
    elif _replies >= 2:
        failed.emit(I18n.t("err.permission"))

func _dialog(native: bool) -> void:
    var fd := FileDialog.new()
    fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
    fd.access = FileDialog.ACCESS_FILESYSTEM
    fd.use_native_dialog = native
    fd.title = _title()
    if _media == "image":
        fd.add_filter("*.png,*.jpg,*.jpeg,*.webp", I18n.t("picker.image"))
    elif _media == "video":
        fd.add_filter("*.mp4,*.ogv", I18n.t("picker.video"))
    elif _media == "gif":
        fd.add_filter("*.gif", I18n.t("picker.gif"))
    elif _all:
        fd.add_filter("*", I18n.t("picker.all_files"))
    else:
        fd.add_filter("*.flac,*.wav,*.wave,*.mp3,*.ogg,*.oga,*.opus,*.aac,*.m4a,*.aif,*.aiff,*.aifc", I18n.t("picker.audio_files"))
    if OS.get_name() == "Android":
        for d in ["/storage/emulated/0/Music", "/storage/emulated/0/Download", "/storage/emulated/0"]:
            if DirAccess.dir_exists_absolute(d):
                fd.current_dir = d
                break
    fd.file_selected.connect(func(p: String): picked.emit(p))
    fd.visibility_changed.connect(func():
        if not fd.visible:
            fd.queue_free.call_deferred())
    add_child(fd)
    fd.popup_centered_ratio(0.95)
