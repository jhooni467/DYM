"""Simulates the audio device and compares the ORIGINAL Music.time() algorithm (copied below)
with the shipped AudioClock. A model test: it demonstrates the failure mode and that the new
clock removes it under the same simulated device; it is not a measurement on a real phone."""
import random, statistics
from loadgd import load
ns = load("AudioClock")
AudioClock = ns["AudioClock"]


class Device:
    """Audio device model: mix buffer period P, output latency L, jittery reads."""
    def __init__(self, L, P=0.0213, seed=1, spikes=True):
        self.L, self.P, self.rnd, self.spikes = L, P, random.Random(seed), spikes
    def play(self, w, frm):
        self.s0, self.frm = w, frm
        self.delta = self.rnd.uniform(0, self.P)  # stale-mix overshoot right after play()
    def raw(self, w):
        """get_playback_position + get_time_since_last_mix - output_latency"""
        r = self.frm + (w - self.s0) - self.L
        r += self.rnd.gauss(0, 0.002)
        if w - self.s0 < self.P:
            r += self.delta
        if self.spikes and self.rnd.random() < 0.02:
            r += self.rnd.choice([-1, 1]) * self.rnd.uniform(0.01, 0.025)  # late mix thread
        return r
    def heard(self, w):
        return self.frm + (w - self.s0) - self.L


class OldMusic:
    """Verbatim logic of the 0.1.2 Music.gd (play/_process/time)."""
    def __init__(self, dev): self.dev = dev
    def play(self, w, frm):
        self.last = -100.0; self.frm = frm; self.playing = True
        if frm < 0: self.lead = True; self.t0 = w
        else: self.lead = False; self.dev.play(w, frm)
    def process(self, w):
        if self.lead and self.frm + (w - self.t0) >= 0.0:
            self.lead = False; self.dev.play(w, 0.0)
    def time(self, w):
        if self.lead: return self.frm + (w - self.t0)
        t = self.dev.raw(w)
        if t < self.last: t = self.last
        self.last = t
        return t


class NewMusic:
    def __init__(self, dev): self.dev, self.c = dev, AudioClock()
    def play(self, w, frm):
        self.frm = frm
        self.c.start(frm, self.dev.L, int(w * 1e6))
        if frm >= 0: self.dev.play(w, frm)
    def process(self, w):
        self.c.advance(int(w * 1e6))
        if self.c.lead:
            if self.c.lead_reached():
                self.c.lead = False; self.dev.play(w, 0.0)
            return
        self.c.correct(self.dev.raw(w))
    def time(self, w): return self.c.time(int(w * 1e6))


def run(cls, L, frm, seconds=5.0, fps=60, seed=1, hitch=None):
    dev = Device(L, seed=seed)
    m = cls(dev)
    w = 100.0
    m.play(w, frm)
    series, errs = [], []
    if frm >= 0: series.append(frm)  # value shown while paused, just before play()/resume/seek
    t_end = w + seconds
    rnd = random.Random(seed + 7)
    while w < t_end:
        dt = 1.0 / fps + rnd.uniform(-0.002, 0.002)
        if hitch and abs((w - 100.0) - hitch) < 1.0 / fps: dt = 0.12
        w += dt
        m.process(w)
        r = m.time(w)
        series.append(r)
        # what the player hears right now (audible from frm onwards)
        if frm >= 0 or (w - 100.0) >= -frm:
            hw = dev.heard(w) if (not isinstance(m, OldMusic) or True) else 0
            errs.append(r - max(hw, frm if frm >= 0 else -1e9))
    back = [min(0.0, series[i + 1] - series[i]) for i in range(len(series) - 1)]
    return min(back) * 1000.0, series, errs


def summarize(label, cls, L, frm, **kw):
    worst = 0.0; worst_err = 0.0
    for seed in range(1, 21):
        b, s, e = run(cls, L, frm, seed=seed, **kw)
        worst = min(worst, b)
        if e: worst_err = max(worst_err, max(abs(x) for x in e[30:]) if len(e) > 30 else 0)
    return worst, worst_err


if __name__ == "__main__":
    print(f"{'scenario':<34}{'algo':<6}{'worst backward step (ms)':>26}{'max |clock-heard| (ms)':>26}")
    ok = True
    for name, frm in [("lead-in -2.0 s -> audio start", -2.0), ("resume/seek at 12.3 s", 12.3)]:
        for L in (0.03, 0.09, 0.2):
            for label, cls in (("old", OldMusic), ("new", NewMusic)):
                b, e = summarize(name, cls, L, frm)
                print(f"{name + f' (L={int(L*1000)}ms)':<34}{label:<6}{b:>26.1f}{e*1000:>26.1f}")
                if label == "new" and b < -1.0: ok = False
    for label, cls in (("old", OldMusic), ("new", NewMusic)):
        b, e = summarize("hitch", cls, 0.09, 3.0, hitch=2.0)
        print(f"{'120 ms frame hitch (L=90ms)':<34}{label:<6}{b:>26.1f}{e*1000:>26.1f}")
        if label == "new" and b < -1.0: ok = False
    print("\nPASS: new clock never steps backwards by >1 ms" if ok else "\nFAIL")
    raise SystemExit(0 if ok else 1)
