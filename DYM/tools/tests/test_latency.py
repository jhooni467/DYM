"""LatencyMeter (the SHIPPED code, transpiled) on synthetic microphone recordings: known delay,
noise, a louder room echo, silence. Not a substitute for trying it with a real speaker + mic."""
import math, random
from loadgd import load
ns = load("LatencyMeter")
M, P = ns["LatencyMeter"], ns["PackedFloat32Array"]
fails = 0
def check(name, ok, info=""):
    global fails
    print(("PASS  " if ok else "FAIL  ") + name + (f"  [{info}]" if info else ""))
    fails += 0 if ok else 1

RATE = 44100
ref = M.chirp(RATE); dref = M.downsample(ref)

def record(delay_ms, gain=0.2, noise=0.005, echo=None, seed=1, dur=0.6):
    rnd = random.Random(seed)
    rec = P([rnd.gauss(0, noise) for _ in range(int(dur * RATE))])
    for d, g in [(delay_ms, gain)] + ([echo] if echo else []):
        s = int(d / 1000 * RATE)
        for i, v in enumerate(ref):
            if s + i < len(rec): rec[s + i] += v * g
    return rec

def measure(rec):
    r = M.find(M.downsample(rec), dref, int(0.55 * RATE / 4))
    return r, r["lag"] * 4 * 1000 / RATE

for d in (38, 120, 265, 410):
    r, ms = measure(record(d, seed=d))
    check(f"delay {d} ms recovered", r["ok"] and abs(ms - d) < 2, f"{ms:.1f} ms, score {r['score']:.2f}")
r, ms = measure(record(90, gain=0.03, noise=0.01))
check("quiet chirp in noise (SNR about 6 dB)", r["ok"] and abs(ms - 90) < 2, f"{ms:.1f} ms score {r['score']:.2f}")
r, ms = measure(record(100, gain=0.15, echo=(160, 0.2)))
check("louder room echo does not win over the direct sound", r["ok"] and abs(ms - 100) < 2, f"{ms:.1f} ms")
r, ms = measure(record(100, gain=0.0, noise=0.02))
check("noise only -> rejected", not r["ok"], f"best score {r['score']:.2f}")
r, ms = measure(P([0.0] * 26000))
check("silent microphone -> rejected", not r["ok"])
c = M.combine(ns["Arr"]([201.0, 199.0, 203.0, 420.0, 200.0, 198.0]))
check("one outlier pulse ignored", c["ok"] and abs(c["ms"] - 200.2) < 0.1 and c["good"] == 5, f"{c['ms']:.1f}")
check("pulses that disagree are rejected", not M.combine(ns["Arr"]([50.0, 140.0, 230.0, 320.0]))["ok"])
check("correction = round trip - reported - mic estimate (clamped)",
      M.correction_ms(260.0, 40.0, 20.0) == 200 and M.correction_ms(2000.0, 0.0, 20.0) == 500)
raise SystemExit(1 if fails else 0)
