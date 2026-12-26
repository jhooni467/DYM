extends Node
## User settings, persisted to user://settings.cfg.

signal changed(key: String)

const PATH := "user://settings.cfg"
const KEYS := ["ui_theme", "skin", "anim", "speed", "particles", "beat_pulse", "hit_sound", "music_vol", "hit_vol", "latency_ms", "lang", "tap_style", "long_style", "guide_seen", "can_fail", "result_sound", "latency_auto", "latency_device", "latency_profiles", "level_fx", "saved_colors", "recent_colors"]
## Changing one of these rebuilds the app chrome (nav bar, gear, brand) and the open page.
const VISUAL := ["ui_theme", "skin", "anim", "lang"]
const LANGS := ["es", "en"]

var ui_theme: String = "light"
var skin: String = "classic"
var anim: bool = true
var speed: int = 5
var particles: bool = true
var beat_pulse: bool = true
var hit_sound: bool = true
var music_vol: float = 0.9
var hit_vol: float = 0.6
var latency_ms: int = 0
## UI language. A fresh install is Spanish (it never follows the phone language); English is selectable.
var lang: String = "es"
var tap_style: String = "block"
var long_style: String = "solid"
## true once the editor first-use guide has been shown
var guide_seen: bool = false
## Energy bar: a run can be lost. Off = practice mode.
var can_fail: bool = true
var result_sound: bool = true
## Automatic latency: apply the saved correction of whatever output is active and warn on a new one.
var latency_auto: bool = true
var latency_device: String = ""
var latency_profiles: Dictionary = {}
## Level backgrounds, video, effects, text and images (off for weak phones or light sensitivity).
var level_fx: bool = true
var saved_colors: Array = []      # hex strings, colour picker
var recent_colors: Array = []

func _ready() -> void:
    var c := ConfigFile.new()
    if c.load(PATH) != OK:
        return
    for k in KEYS:
        var v: Variant = c.get_value("s", k, get(k))
        if typeof(v) == typeof(get(k)):   # ignore values of the wrong type from an old / edited file
            set(k, v)
    if not LANGS.has(lang):
        lang = "es"
    tap_style = NoteArt.tap_style(tap_style)
    long_style = NoteArt.long_style(long_style)
    if not DUI.SKINS.has(skin):
        skin = "classic"

func update(key: String, value) -> void:
    set(key, value)
    var c := ConfigFile.new()
    for k in KEYS:
        c.set_value("s", k, get(k))
    c.save(PATH)
    changed.emit(key)

## Sets the latency correction and remembers it for the current output device.
func set_latency(ms: int) -> void:
    if latency_device != "":
        var p := latency_profiles.duplicate()
        p[latency_device] = ms
        update("latency_profiles", p)
    update("latency_ms", ms)

## Called when the active output device (AudioRoute id) is seen. Returns "" (nothing to tell),
## "applied" (saved correction restored) or "new" (unknown device: not calibrated yet).
func use_device(id: String) -> String:
    if id == latency_device:
        return ""
    var first := latency_device == ""
    update("latency_device", id)
    if first:
        if latency_ms != 0:
            set_latency(latency_ms)
        return ""
    if not latency_auto:
        return ""
    if latency_profiles.has(id):
        update("latency_ms", int(latency_profiles[id]))
        return "applied"
    update("latency_ms", 0)
    return "new"
