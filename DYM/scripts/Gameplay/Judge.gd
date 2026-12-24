class_name Judge
extends RefCounted
## Judging rules for the Tiles pack, separated from drawing/input so they can be unit-tested
## (tools/tests). The numbers are the game's original rules; what changed is HOW input is matched:
##  - a press takes the EARLIEST pending note of its lane inside the hit window (a fast double tap
##    hits two consecutive notes in order instead of stealing the later one);
##  - the late edge of the window equals the miss time (0.16 s) so a press can no longer hit or
##    miss depending on frame phase;
##  - a held note survives short interruptions (finger bounce, touch-cancel) via a grace window and
##    can be re-pressed in the same lane; it can never be completed for free while no finger is
##    down, and pausing never leaves a hold stuck.
##
## Note dictionary: {i: unique id, t: head time, e: end time, k: lane, l: is long, s: state, gr: grace deadline}

const WINDOW := 0.18
const PERFECT := 0.07
const MISS_AFTER := 0.16
const LOOKAHEAD := 0.25
const TAIL := 0.15
const GRACE_UP := 0.10
const GRACE_CANCEL := 0.25
const RESUME_GRACE := 0.6
const FOREVER := 1.0e9
## Energy bar: a run is lost when it empties. Draining is scaled so that short levels can be lost too.
const HEALTH_MAX := 100.0
const GAIN_PERFECT := 2.0
const GAIN_GOOD := 1.0

const PENDING := 0
const HIT := 1
const MISSED := 2
const HOLDING := 3
const DONE := 4
const LIFTED := 5

var notes: Array = []
var lifted: Array = []
var holds := {}
var lo := 0
var score := 0
var combo := 0
var max_combo := 0
var n_perf := 0
var n_good := 0
var n_miss := 0
var total := 0
var health := 100.0
var drain := 8.0
var fail_enabled := true

static func _before(a, b) -> bool:
    return float(a["t"]) < float(b["t"])

## raw: level notes {t: beat, k: lane, l: beats}. Notes earlier than from + 1 s are skipped.
func build(raw: Array, offset_s: float, spb: float, from: float) -> void:
    notes.clear()
    lifted.clear()
    holds.clear()
    lo = 0
    score = 0
    combo = 0
    max_combo = 0
    n_perf = 0
    n_good = 0
    n_miss = 0
    for r in raw:
        var t: float = offset_s + float(r["t"]) * spb
        if t < from + 1.0:
            continue
        var ln: float = float(r["l"]) * spb
        notes.append({"i": 0, "t": t, "e": t + ln, "k": int(r["k"]), "l": ln > 0.0, "s": PENDING, "gr": 0.0})
    notes.sort_custom(_before)
    for j in range(notes.size()):
        notes[j]["i"] = j
    total = notes.size()
    health = HEALTH_MAX
    drain = clampf(100.0 / maxf(ceilf(float(total) * 0.5), 1.0), 8.0, 34.0)

func failed() -> bool:
    return fail_enabled and health <= 0.0

## True while any note is still waiting for a verdict.
func unresolved() -> bool:
    for i in range(lo, notes.size()):
        var s: int = int(notes[i]["s"])
        if s == PENDING or s == HOLDING or s == LIFTED:
            return true
    return false

## Gives every open note a verdict when the run ends. `reach` is the last song time that could be
## heard: notes placed after it could never be played, so they are removed from the total instead of
## being counted as misses.
func close_out(reach: float) -> void:
    for i in range(lo, notes.size()):
        var n = notes[i]
        var s: int = int(n["s"])
        if s == HOLDING:
            _complete(n)
        elif s == LIFTED:
            _miss(n)
        elif s == PENDING:
            if float(n["t"]) <= reach:
                _miss(n)
            else:
                n["s"] = DONE
                total -= 1
    holds.clear()

func _drop(arr: Array, n: Dictionary) -> void:
    for j in range(arr.size()):
        if int(arr[j]["i"]) == int(n["i"]):
            arr.remove_at(j)
            return

func _miss(n: Dictionary) -> void:
    n["s"] = MISSED
    n_miss += 1
    combo = 0
    health = maxf(health - drain, 0.0)
    _drop(lifted, n)

func _complete(n: Dictionary) -> void:
    n["s"] = DONE
    score += 100
    _drop(lifted, n)
    for k in holds.keys():
        if int(holds[k]["i"]) == int(n["i"]):
            holds.erase(k)

## Touch-down. Returns {"kind": "hit"|"rehold"|"empty", "perfect": bool, "hold": bool, "note": note or null}.
func press(idx: int, lane: int, t: float) -> Dictionary:
    if holds.has(idx):
        release(idx, t, true)
    var best = null
    for i in range(lo, notes.size()):
        var n = notes[i]
        if float(n["t"]) > t + LOOKAHEAD:
            break
        if int(n["k"]) == lane and int(n["s"]) == PENDING:
            var d: float = float(n["t"]) - t
            if d >= -MISS_AFTER and d < WINDOW:
                best = n
                break
    if best == null:
        for n2 in lifted:
            if int(n2["k"]) == lane and t <= float(n2["gr"]):
                n2["s"] = HOLDING
                _drop(lifted, n2)
                holds[idx] = n2
                return {"kind": "rehold", "perfect": false, "hold": true, "note": n2}
        return {"kind": "empty", "perfect": false, "hold": false, "note": null}
    var perfect: bool = absf(float(best["t"]) - t) < PERFECT
    if perfect:
        n_perf += 1
    else:
        n_good += 1
    combo += 1
    max_combo = maxi(max_combo, combo)
    health = minf(health + (GAIN_PERFECT if perfect else GAIN_GOOD), HEALTH_MAX)
    var mult: float = 1.0 + minf(floorf(float(combo) / 10.0), 10.0) * 0.1
    score += int((300.0 if perfect else 150.0) * mult)
    if best["l"]:
        best["s"] = HOLDING
        holds[idx] = best
    else:
        best["s"] = HIT
    return {"kind": "hit", "perfect": perfect, "hold": best["l"], "note": best}

## Touch-up or touch-cancel of a pointer. A release near the end completes the hold; an early one
## starts a grace window (longer for a cancel, which the player did not do on purpose).
func release(idx: int, t: float, cancelled: bool) -> Dictionary:
    if not holds.has(idx):
        return {"kind": "none"}
    var n = holds[idx]
    holds.erase(idx)
    if int(n["s"]) != HOLDING:
        return {"kind": "none"}
    if t >= float(n["e"]) - TAIL:
        _complete(n)
        return {"kind": "done"}
    n["s"] = LIFTED
    n["gr"] = t + (GRACE_CANCEL if cancelled else GRACE_UP)
    lifted.append(n)
    return {"kind": "lifted"}

## Per-frame state machine (misses, hold completion, hold grace expiry).
func update(t: float) -> void:
    for i in range(lo, notes.size()):
        var n = notes[i]
        if float(n["t"]) > t:
            break
        var s: int = int(n["s"])
        if s == PENDING:
            if t > float(n["t"]) + MISS_AFTER:
                _miss(n)
        elif s == HOLDING:
            if t >= float(n["e"]):
                _complete(n)
        elif s == LIFTED:
            if t >= float(n["e"]) - TAIL:
                _complete(n)
            elif t > float(n["gr"]):
                _miss(n)
    while lo < notes.size() and float(notes[lo]["e"]) < t - 0.5:
        lo += 1

## The game was paused / lost focus: touches are gone, every hold waits for a fresh press.
func interrupt_all() -> void:
    for k in holds.keys():
        var n = holds[k]
        if int(n["s"]) == HOLDING:
            n["s"] = LIFTED
            n["gr"] = FOREVER
            lifted.append(n)
    holds.clear()

## After a pause: interrupted holds get RESUME_GRACE seconds to be pressed again.
func resume_grace(t: float) -> void:
    for n in lifted:
        if float(n["gr"]) > FOREVER * 0.5:
            n["gr"] = t + RESUME_GRACE

func accuracy() -> float:
    if total == 0:
        return 1.0
    return (float(n_perf) + float(n_good) * 0.6) / float(total)
