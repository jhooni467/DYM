extends Node
## Audio playback + clock. time() is the "heard" song position, produced by AudioClock:
## dead-reckoned from the wall clock and steered by the audio device position (never by frame
## delta, never stepping backwards). See AudioClock.gd for why.

signal app_paused

const END_GUARD_US := 250000
## If the device never reports the player as stopped, the song is over anyway this long after its end.
const END_SLACK := 0.5
const SINK_DB := -50.0

var sfx: AudioStreamPlayer
var _fx: Tween = null

var player: AudioStreamPlayer
var stream: AudioStream = null
var playing := false
var ended := false
var clock := AudioClock.new()
var _hits: Array = []
var _hi := 0
var _paused_pos := 0.0
var _started_us := 0
var _blips := {}
var last_error := ""
var _cache_path := ""
## Tests / headless simulations can replace the device reading with their own Callable.
var raw_override := Callable()

func _ready() -> void:
    process_mode = Node.PROCESS_MODE_ALWAYS
    process_priority = -1000   # advance the clock before any consumer reads it this frame
    player = AudioStreamPlayer.new()
    add_child(player)
    sfx = AudioStreamPlayer.new()
    add_child(sfx)
    for i in 6:
        var p := AudioStreamPlayer.new()
        add_child(p)
        _hits.append(p)
    Settings.changed.connect(func(_k): _apply_volume())
    _apply_volume()

func _apply_volume() -> void:
    player.volume_db = linear_to_db(maxf(Settings.music_vol, 0.0001))

## Coroutine (`await`): reads / prepares the song on a worker thread so the UI keeps animating even
## for a large decoded FLAC. Instant when the same song is already loaded.
func load_song_async(song: Dictionary) -> bool:
    stop()
    var path := str(song["file"])
    if stream != null and path == _cache_path:
        player.stream = stream
        return true
    var th := Thread.new()
    th.start(AudioLoader.load_song_stream.bind(song))
    while th.is_alive():
        await get_tree().process_frame
    var r: Dictionary = th.wait_to_finish()
    if r["stream"] == null:
        last_error = r["error"]
        unload()
        return false
    stream = r["stream"]
    _cache_path = path
    player.stream = stream
    last_error = ""
    return true

func unload() -> void:
    _reset_fx()
    player.stop()
    playing = false
    ended = false
    stream = null
    _cache_path = ""
    player.stream = null

## Cancels a running end-of-level fade and restores normal pitch and volume.
func _reset_fx() -> void:
    if _fx != null and _fx.is_valid():
        _fx.kill()
    _fx = null
    player.pitch_scale = 1.0
    _apply_volume()

## End of a run: freezes the song clock and lets the audio die away over `seconds`.
## pitch_to < 1 also drags the pitch down (the "tape stop" used for a defeat).
func end_fade(seconds: float, pitch_to: float) -> void:
    if not playing:
        return
    var in_lead: bool = clock.lead
    _paused_pos = time()
    playing = false
    if in_lead:
        player.stop()
        return
    _reset_fx()
    _fx = create_tween().set_parallel(true)
    if pitch_to < 1.0:
        _fx.tween_property(player, "pitch_scale", pitch_to, seconds).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
    _fx.tween_property(player, "volume_db", SINK_DB, seconds).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
    _fx.chain().tween_callback(_fade_done)

func _fade_done() -> void:
    player.stop()
    _fx = null
    player.pitch_scale = 1.0
    _apply_volume()

## One-shot effect sound (independent of the song player). Missing files are ignored.
func play_sfx(path: String) -> void:
    if not ResourceLoader.exists(path):
        return
    sfx.stream = load(path)
    sfx.volume_db = linear_to_db(maxf(Settings.music_vol, 0.0001))
    sfx.play()

func stop_sfx() -> void:
    sfx.stop()

func duration() -> float:
    return stream.get_length() if stream != null else 0.0

func paused_pos() -> float:
    return _paused_pos

func output_latency() -> float:
    return AudioServer.get_output_latency()

## Negative `from` gives a silent lead-in before the audio starts.
func play(from: float = 0.0) -> void:
    if stream == null:
        return
    _reset_fx()
    player.stop()
    if from >= duration():
        playing = false
        ended = true
        _paused_pos = duration()
        return
    playing = true
    ended = false
    _started_us = Time.get_ticks_usec()
    clock.start(from, output_latency(), _started_us)
    if from >= 0.0:
        player.play(from)

func _raw() -> float:
    if raw_override.is_valid():
        return float(raw_override.call())
    return player.get_playback_position() + AudioServer.get_time_since_last_mix() - output_latency()

func _process(_d: float) -> void:
    if not playing:
        return
    var now := Time.get_ticks_usec()
    clock.advance(now)
    if clock.lead:
        if clock.lead_reached():
            clock.lead = false
            player.play(0.0)
        return
    if now - _started_us > END_GUARD_US and (not player.playing or clock.time(now) >= duration() + END_SLACK):
        player.stop()
        playing = false
        ended = true
        _paused_pos = duration()
        return
    clock.correct(_raw())

func pause() -> void:
    if _fx != null:
        _reset_fx()
        player.stop()
    if not playing:
        return
    _paused_pos = time()
    player.stop()
    playing = false

func resume() -> void:
    play(_paused_pos)

func toggle() -> void:
    if playing:
        pause()
    else:
        resume()

func stop() -> void:
    _reset_fx()
    player.stop()
    playing = false
    ended = false
    _paused_pos = 0.0

func seek(t: float) -> void:
    t = clampf(t, 0.0, duration())
    ended = false
    if playing:
        play(t)
    else:
        _paused_pos = t

func time() -> float:
    if not playing:
        return _paused_pos
    return clock.time(Time.get_ticks_usec())

func blip(freq: float) -> void:
    if not Settings.hit_sound:
        return
    if not _blips.has(freq):
        _blips[freq] = _make_blip(freq)
    var p: AudioStreamPlayer = _hits[_hi]
    _hi = (_hi + 1) % _hits.size()
    p.stream = _blips[freq]
    p.volume_db = linear_to_db(maxf(Settings.hit_vol * 0.6, 0.0001))
    p.play()

func _make_blip(f: float) -> AudioStreamWAV:
    var n := int(44100 * 0.06)
    var d := PackedByteArray()
    d.resize(n * 2)
    for i in n:
        var s := sin(TAU * f * float(i) / 44100.0) * exp(-float(i) / (float(n) * 0.25)) * 0.8
        d.encode_s16(i * 2, int(s * 32767.0))
    var w := AudioStreamWAV.new()
    w.format = AudioStreamWAV.FORMAT_16_BITS
    w.mix_rate = 44100
    w.data = d
    return w

func _notification(what: int) -> void:
    if what == NOTIFICATION_APPLICATION_PAUSED:
        pause()   # never keep the clock running while Android has suspended the audio
        app_paused.emit()
    elif what == NOTIFICATION_APPLICATION_FOCUS_OUT:
        app_paused.emit()
