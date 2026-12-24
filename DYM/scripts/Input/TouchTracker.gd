class_name TouchTracker
extends RefCounted
## Pure touch bookkeeping for gameplay (no scene/engine access, unit-tested in tools/tests).
##
## - Every accepted down() is a real press; an up() is only reported for a pointer that is
##   currently down, so duplicated / stray releases can never end someone else's hold.
## - A down() for a pointer index that is still "down" means its up was lost (focus loss,
##   gesture takeover): the stale press is handed back so the caller can release it first.
## - Same-lane presses closer than BOUNCE_US are driver bounce and are dropped. This is far below
##   the fastest legitimate repeat (1/16 at 300 BPM = 50 ms), so real double taps always pass.
## - A press within DOUBLE_US of the previous press in the same lane is flagged `double`. Nothing
##   waits for it: single presses are always handled immediately on touch-down.

const BOUNCE_US := 30000
const DOUBLE_US := 280000
const LONG_US := 350000

var active := {}
var last_down := {}

func reset() -> void:
    active.clear()
    last_down.clear()

## Returns {"ok": bool, "double": bool, "stale": Dictionary, "why": String}.
func down(idx: int, lane: int, now: int) -> Dictionary:
    var stale := {}
    if active.has(idx):
        stale = active[idx]
        stale["index"] = idx
        active.erase(idx)
    if last_down.has(lane):
        var gap: int = now - int(last_down[lane])
        if gap >= 0 and gap < BOUNCE_US:
            return {"ok": false, "double": false, "stale": stale, "why": "bounce"}
    var dbl := false
    if last_down.has(lane):
        dbl = (now - int(last_down[lane])) <= DOUBLE_US
    last_down[lane] = now
    active[idx] = {"lane": lane, "down": now}
    return {"ok": true, "double": dbl, "stale": stale, "why": ""}

## Returns {} for an unknown pointer, else {"index","lane","held_us","cancelled","long"}.
func up(idx: int, now: int, cancelled: bool) -> Dictionary:
    if not active.has(idx):
        return {}
    var tch: Dictionary = active[idx]
    active.erase(idx)
    var held: int = now - int(tch["down"])
    return {"index": idx, "lane": int(tch["lane"]), "held_us": held, "cancelled": cancelled, "long": held >= LONG_US}

## Ends every pointer (app paused / focus lost). Returns the list of up() results.
func release_all(now: int, cancelled: bool) -> Array:
    var out: Array = []
    for k in active.keys():
        out.append(up(int(k), now, cancelled))
    return out
