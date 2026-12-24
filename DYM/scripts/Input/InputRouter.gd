class_name InputRouter
extends RefCounted
## Glue between raw pointer events and the judge (portable, unit-tested). TilesGame feeds it
## touch-down / touch-up / touch-cancel / pause and draws what comes back.
##   now_us = wall clock in microseconds (debounce / double-tap timing)
##   t      = game time in seconds (Music clock minus the user latency setting)

var judge := Judge.new()
var tracker := TouchTracker.new()
var doubles := 0
var ignored := 0

func reset() -> void:
    tracker.reset()
    doubles = 0
    ignored = 0

## Returns the judge result plus {"double": bool}; kind "ignored" means a duplicate or bounce.
func on_down(idx: int, lane: int, now_us: int, t: float) -> Dictionary:
    var r := tracker.down(idx, lane, now_us)
    var stale: Dictionary = r["stale"]
    if not stale.is_empty():
        judge.release(idx, t, true)
    if not r["ok"]:
        ignored += 1
        return {"kind": "ignored", "double": false, "perfect": false, "hold": false, "note": null}
    var res := judge.press(idx, lane, t)
    res["double"] = r["double"]
    if r["double"]:
        doubles += 1
    return res

## touch-up (cancelled=false) or touch-cancel (cancelled=true)
func on_up(idx: int, now_us: int, t: float, cancelled: bool) -> Dictionary:
    var r := tracker.up(idx, now_us, cancelled)
    if r.is_empty():
        return {"kind": "none"}
    return judge.release(idx, t, cancelled)

## App paused / focus lost / game paused: all touches are gone, holds wait for a fresh press.
func on_pause() -> void:
    judge.interrupt_all()
    tracker.reset()
