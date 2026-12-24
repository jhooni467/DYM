class_name AudioClock
extends RefCounted
## Pure clock model behind Music.time() (no engine access, so it is unit-testable).
##
## Why it exists: the audio device only reports its position in coarse steps (one mix buffer),
## and the old code read it directly every call. That produced two kinds of backward jumps:
##   1. the silent lead-in ran on the wall clock WITHOUT the output latency while the audio
##      clock subtracts it, so the song start jumped back by ~the device latency;
##   2. every play()/resume/seek restarted at (position - latency), i.e. a jump back as well.
## Here the clock is dead-reckoned from the wall clock (smooth, monotonic) and steered towards the
## audio device reading by changing its RATE, never by stepping backwards. Only a forward snap is
## allowed (audio is far ahead of the clock, e.g. after a long frame hitch).
##
## time() is the "heard" position: device position - output latency. Callers pass wall time in
## microseconds so tests can drive it with a simulated clock.

const SNAP_AHEAD := 0.12
const RATE_GAIN := 2.0
const RATE_MIN := 0.5
const RATE_MAX := 1.5

var est := 0.0
var est_us := 0
var rate := 1.0
var hold := 0.0
var lead := false
var lat := 0.0

## Starts the clock for play(from). Negative `from` = silent lead-in before the audio starts.
## The reported time never goes below `from` (hold), so after a resume or seek the clock waits
## for the audio to actually become audible instead of jumping back by the output latency.
func start(from: float, latency: float, now_us: int) -> void:
    lat = latency
    hold = from
    rate = 1.0
    est = from - latency
    est_us = now_us
    lead = from < 0.0

func time(now_us: int) -> float:
    var t := est + float(now_us - est_us) / 1000000.0 * rate
    return maxf(t, hold)

## Folds elapsed wall time into the estimate. Continuous: time() gives the same value before and
## after this call.
func advance(now_us: int) -> void:
    est += float(now_us - est_us) / 1000000.0 * rate
    est_us = now_us

## True when the lead-in is over and the audio player must be started (its output becomes
## audible `lat` seconds later, exactly when the clock reaches 0).
func lead_reached() -> bool:
    return est + lat >= 0.0

## Steers the clock towards the device reading (call once per frame after advance()).
func correct(raw: float) -> void:
    var err := raw - est
    if err > SNAP_AHEAD:
        est = raw
        rate = 1.0
    else:
        rate = clampf(1.0 + err * RATE_GAIN, RATE_MIN, RATE_MAX)
