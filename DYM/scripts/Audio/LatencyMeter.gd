class_name LatencyMeter
extends RefCounted
## Math of the acoustic latency calibration (portable, unit-tested with synthetic recordings).
## A short chirp is played and recorded by the microphone; normalised cross-correlation finds when
## it arrived. Recordings are downsampled 4x first so GDScript can do this in a couple of seconds.

const FACTOR := 4
const F0 := 1000.0
const F1 := 3200.0
const CHIRP_S := 0.04
const MIN_SCORE := 0.3
const EARLY_RATIO := 0.6
const AGREE_MS := 25.0
const MIN_GOOD := 3

static func idiv(a: int, b: int) -> int:
    return int(floorf(float(a) / float(b)))

static func chirp(rate: int) -> PackedFloat32Array:
    var n := int(CHIRP_S * float(rate))
    var out := PackedFloat32Array()
    out.resize(n)
    for i in range(n):
        var t := float(i) / float(rate)
        var ph := TAU * (F0 * t + (F1 - F0) * t * t / (2.0 * CHIRP_S))
        var win := 0.5 - 0.5 * cos(TAU * float(i) / float(n - 1))
        out[i] = sin(ph) * win
    return out

static func downsample(x: PackedFloat32Array) -> PackedFloat32Array:
    var n := idiv(x.size(), FACTOR)
    var out := PackedFloat32Array()
    out.resize(n)
    for i in range(n):
        var j: int = i * FACTOR
        out[i] = (x[j] + x[j + 1] + x[j + 2] + x[j + 3]) * 0.25
    return out

## rec / ref_sig already downsampled. Returns {"ok", "lag" (downsampled samples), "score"}: the FIRST
## strong arrival (the direct sound), not a later, possibly louder, room echo.
static func find(rec: PackedFloat32Array, ref_sig: PackedFloat32Array, max_lag: int) -> Dictionary:
    var m: int = ref_sig.size()
    var lags: int = mini(max_lag, rec.size() - m)
    if lags <= 0 or m < 8:
        return {"ok": false, "lag": 0, "score": 0.0}
    var ref_e := 0.0
    for k in range(m):
        ref_e += ref_sig[k] * ref_sig[k]
    var pre := PackedFloat32Array()
    pre.resize(rec.size() + 1)
    var run := 0.0
    for i in range(rec.size()):
        run += rec[i] * rec[i]
        pre[i + 1] = run
    var max_e := 0.0
    for lag in range(lags):
        max_e = maxf(max_e, pre[lag + m] - pre[lag])
    var scores := PackedFloat32Array()
    scores.resize(lags)
    var best := 0.0
    for lag in range(lags):
        var e: float = pre[lag + m] - pre[lag]
        if e <= max_e * 0.01 or e <= 0.0000001:
            scores[lag] = 0.0
            continue
        var acc := 0.0
        for k in range(m):
            acc += rec[lag + k] * ref_sig[k]
        var sc: float = absf(acc) / sqrt(e * ref_e)
        scores[lag] = sc
        best = maxf(best, sc)
    if best < MIN_SCORE:
        return {"ok": false, "lag": 0, "score": best}
    var need: float = maxf(best * EARLY_RATIO, MIN_SCORE)
    for lag in range(lags):
        if scores[lag] >= need:
            var peak: int = lag
            for q in range(lag, mini(lag + idiv(m, 2), lags)):
                if scores[q] > scores[peak]:
                    peak = q
            return {"ok": true, "lag": peak, "score": scores[peak]}
    return {"ok": false, "lag": 0, "score": best}

## Median of the pulses, accepted only if at least MIN_GOOD of them agree.
static func combine(values_ms: Array) -> Dictionary:
    if values_ms.size() < MIN_GOOD:
        return {"ok": false, "ms": 0.0, "good": values_ms.size()}
    var v := values_ms.duplicate()
    v.sort()
    var med: float = v[idiv(v.size(), 2)]
    var sum := 0.0
    var good := 0
    for x in v:
        if absf(float(x) - med) <= AGREE_MS:
            sum += float(x)
            good += 1
    if good < MIN_GOOD:
        return {"ok": false, "ms": med, "good": good}
    return {"ok": true, "ms": sum / float(good), "good": good}

## Extra correction for the game: the round trip minus the output latency Android already reports
## (the clock compensates that) minus an estimate of the microphone's own delay.
static func correction_ms(round_trip_ms: float, reported_ms: float, input_ms: float) -> int:
    return clampi(int(roundf(round_trip_ms - reported_ms - input_ms)), -150, 500)
