class_name BpmAnalyzer
extends Node
## Estimates tempo. Godot cannot decode MP3/OGG to raw PCM in GDScript, so the
## song is played silently (capture bus + -80 dB) at 3x speed and the captured
## energy envelope is analysed (onset flux -> autocorrelation). The result is an
## ESTIMATE; it reports a confidence value and half/double alternatives.

signal progress(fraction: float)
signal finished(result: Dictionary)

const BUS_NAME := "DYM_Analyze"
const PITCH := 3.0
const HOP := 256

## If the panel is closed while analysing, the temporary bus must not leak.
func _exit_tree() -> void:
    var i := AudioServer.get_bus_index(BUS_NAME)
    if i >= 0:
        AudioServer.remove_bus(i)

func run(stream: AudioStream, max_seconds: float = 75.0) -> void:
    var idx := AudioServer.bus_count
    AudioServer.add_bus(idx)
    AudioServer.set_bus_name(idx, BUS_NAME)
    var cap := AudioEffectCapture.new()
    cap.buffer_length = 0.5
    AudioServer.add_bus_effect(idx, cap)
    var amp := AudioEffectAmplify.new()
    amp.volume_db = -80.0
    AudioServer.add_bus_effect(idx, amp)
    var p := AudioStreamPlayer.new()
    p.stream = stream
    p.bus = BUS_NAME
    p.pitch_scale = PITCH
    add_child(p)
    p.play()
    var env := PackedFloat32Array()
    var acc := 0.0
    var cnt := 0
    var dur := minf(stream.get_length(), max_seconds)
    var guard := 0
    while p.playing and p.get_playback_position() < dur and guard < 6000:
        guard += 1
        await get_tree().process_frame
        var n := cap.get_frames_available()
        if n > 0:
            var frames: PackedVector2Array = cap.get_buffer(n)
            for i in frames.size():
                var m: float = (frames[i].x + frames[i].y) * 0.5
                acc += m * m
                cnt += 1
                if cnt >= HOP:
                    env.append(sqrt(acc / float(cnt)))
                    acc = 0.0
                    cnt = 0
        progress.emit(clampf(p.get_playback_position() / maxf(dur, 0.1), 0.0, 1.0))
    p.stop()
    p.queue_free()
    AudioServer.remove_bus(AudioServer.get_bus_index(BUS_NAME))
    var dt := float(HOP) * PITCH / AudioServer.get_mix_rate()
    var res: Dictionary = await _estimate(env, dt)
    finished.emit(res)

func _estimate(env: PackedFloat32Array, dt: float) -> Dictionary:
    var n := env.size()
    if n < 300:
        return {"ok": false}
    var f := PackedFloat32Array()
    f.resize(n)
    var prev: float = log(1.0 + env[0] * 40.0)
    for i in range(1, n):
        var c: float = log(1.0 + env[i] * 40.0)
        f[i] = maxf(0.0, c - prev)
        prev = c
    var bpms: Array = []
    var scores: Array = []
    var b := 70.0
    var k := 0
    while b <= 180.0:
        var w: float = exp(-pow(log(b / 120.0) / log(2.0), 2.0) / 0.72)
        bpms.append(b)
        scores.append(_score(f, b, dt) * w)
        b += 0.5
        k += 1
        if k % 20 == 0:
            await get_tree().process_frame
    var bi := 0
    for i in scores.size():
        if scores[i] > scores[bi]:
            bi = i
    var best_b: float = bpms[bi]
    var best_s: float = scores[bi]
    var second := 0.0
    for i in scores.size():
        if absf(float(bpms[i]) - best_b) / best_b > 0.04 and float(scores[i]) > second:
            second = scores[i]
    var conf := 0.0
    if best_s > 0.0:
        conf = clampf((best_s / maxf(second, 0.0000001) - 1.0) * 2.0, 0.0, 1.0)
    var rb := best_b
    var rs := -1.0
    var x := best_b - 0.6
    while x <= best_b + 0.6:
        var s2 := _score(f, x, dt)
        if s2 > rs:
            rs = s2
            rb = x
        x += 0.1
    var lag := 60.0 / (rb * dt)
    var bp := 0
    var bsum := -1.0
    for p in range(int(lag)):
        var sum := 0.0
        var pos := float(p)
        while pos < float(n - 1):
            sum += f[int(round(pos))]
            pos += lag
        if sum > bsum:
            bsum = sum
            bp = p
    var off := (float(bp) + 0.5) * dt * 1000.0
    return {"ok": true, "bpm": rb, "confidence": conf, "offset_ms": off, "half": rb / 2.0, "double": rb * 2.0}

func _score(f: PackedFloat32Array, b: float, dt: float) -> float:
    var lag := 60.0 / (b * dt)
    var n := f.size()
    var m := int(float(n) - lag * 2.0) - 2
    if m < 10:
        return 0.0
    var s := 0.0
    for i in range(m):
        var a := float(i) + lag
        var k := int(a)
        var r := a - float(k)
        var a2 := float(i) + lag * 2.0
        var k2 := int(a2)
        var r2 := a2 - float(k2)
        s += f[i] * ((f[k] * (1.0 - r) + f[k + 1] * r) + 0.5 * (f[k2] * (1.0 - r2) + f[k2 + 1] * r2))
    return s / float(m)
