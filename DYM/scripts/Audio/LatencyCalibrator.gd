class_name LatencyCalibrator
extends Node
## Acoustic latency calibration: plays chirps through the current output (e.g. a Bluetooth speaker)
## and records them with the microphone. Recording is only used in memory and then discarded.
## Needs the RECORD_AUDIO permission and audio/driver/enable_input (project.godot).

signal status(stage: String, fraction: float)
signal done(result: Dictionary)

const BUS := "DYM_Mic"
const PULSES := 6
const LISTEN_MS := 1100
## The microphone path has its own delay that no API reports; typical Android value.
const INPUT_EST_MS := 20.0

var cancelled := false
var _mic: AudioStreamPlayer = null
var _out: AudioStreamPlayer = null

func _exit_tree() -> void:
    _cleanup()

func _cleanup() -> void:
    if _mic != null and is_instance_valid(_mic):
        _mic.stop()
        _mic.queue_free()
    _mic = null
    if _out != null and is_instance_valid(_out):
        _out.stop()
        _out.queue_free()
    _out = null
    var i := AudioServer.get_bus_index(BUS)
    if i >= 0:
        AudioServer.remove_bus(i)

func _fail(code: String) -> void:
    _cleanup()
    done.emit({"ok": false, "error": code})

func _permission() -> bool:
    if OS.get_name() != "Android":
        return true
    if OS.get_granted_permissions().has("android.permission.RECORD_AUDIO"):
        return true
    var st := {"done": false, "ok": false}
    var cb := func(permission: String, granted: bool):
        if permission.ends_with("RECORD_AUDIO"):
            st["done"] = true
            st["ok"] = granted
    get_tree().on_request_permissions_result.connect(cb)
    var already := OS.request_permission("android.permission.RECORD_AUDIO")
    var t0 := Time.get_ticks_msec()
    while not already and not st["done"] and not cancelled and Time.get_ticks_msec() - t0 < 60000:
        await get_tree().process_frame
    get_tree().on_request_permissions_result.disconnect(cb)
    return already or st["ok"] or OS.get_granted_permissions().has("android.permission.RECORD_AUDIO")

func _wav(samples: PackedFloat32Array, rate: int) -> AudioStreamWAV:
    var d := PackedByteArray()
    d.resize(samples.size() * 2)
    for i in samples.size():
        d.encode_s16(i * 2, int(samples[i] * 0.9 * 32767.0))
    var w := AudioStreamWAV.new()
    w.format = AudioStreamWAV.FORMAT_16_BITS
    w.mix_rate = rate
    w.data = d
    return w

func run() -> void:
    cancelled = false
    var allowed: bool = await _permission()
    if cancelled:
        _fail("cancelled")
        return
    if not allowed:
        _fail("permission")
        return
    if not bool(ProjectSettings.get_setting("audio/driver/enable_input", false)):
        _fail("no_mic")
        return
    Music.stop()
    var idx := AudioServer.bus_count
    AudioServer.add_bus(idx)
    AudioServer.set_bus_name(idx, BUS)
    var cap := AudioEffectCapture.new()
    cap.buffer_length = 2.0
    AudioServer.add_bus_effect(idx, cap)
    var amp := AudioEffectAmplify.new()
    amp.volume_db = -80.0          # the microphone is captured, never played back (no feedback)
    AudioServer.add_bus_effect(idx, amp)
    _mic = AudioStreamPlayer.new()
    _mic.stream = AudioStreamMicrophone.new()
    _mic.bus = BUS
    add_child(_mic)
    _mic.play()
    var rate := int(AudioServer.get_mix_rate())
    _out = AudioStreamPlayer.new()
    _out.stream = _wav(LatencyMeter.chirp(rate), rate)
    add_child(_out)
    status.emit("listening", 0.0)
    await get_tree().create_timer(0.7).timeout
    if cap.get_frames_available() == 0:
        _fail("no_mic")
        return
    var recs: Array = []
    for p in PULSES:
        if cancelled:
            _fail("cancelled")
            return
        status.emit("listening", float(p) / float(PULSES))
        cap.clear_buffer()
        _out.play()
        var rec := PackedFloat32Array()
        var t0 := Time.get_ticks_msec()
        while Time.get_ticks_msec() - t0 < LISTEN_MS:
            await get_tree().process_frame
            var n := cap.get_frames_available()
            if n > 0:
                var frames: PackedVector2Array = cap.get_buffer(n)
                for f in frames:
                    rec.append((f.x + f.y) * 0.5)
        recs.append(rec)
    var reported := AudioServer.get_output_latency() * 1000.0
    _cleanup()
    status.emit("analyzing", 1.0)
    var th := Thread.new()
    th.start(_analyze.bind(recs, rate))
    while th.is_alive():
        await get_tree().process_frame
    var res: Dictionary = th.wait_to_finish()
    if cancelled:
        done.emit({"ok": false, "error": "cancelled"})
        return
    if not res["ok"]:
        done.emit({"ok": false, "error": "weak"})
        return
    done.emit({"ok": true, "error": "", "round_trip_ms": res["ms"], "reported_ms": reported, "input_ms": INPUT_EST_MS,
        "correction_ms": LatencyMeter.correction_ms(float(res["ms"]), reported, INPUT_EST_MS)})

## Worker thread: pure computation only.
static func _analyze(recs: Array, rate: int) -> Dictionary:
    var ref_sig := LatencyMeter.downsample(LatencyMeter.chirp(rate))
    var max_lag := LatencyMeter.idiv(rate, LatencyMeter.FACTOR)     # up to 1 s round trip
    var values: Array = []
    for rec in recs:
        var r := LatencyMeter.find(LatencyMeter.downsample(rec), ref_sig, max_lag)
        if r["ok"]:
            values.append(float(r["lag"]) * float(LatencyMeter.FACTOR) * 1000.0 / float(rate))
    return LatencyMeter.combine(values)
