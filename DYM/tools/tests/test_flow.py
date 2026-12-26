"""Level completion / victory / defeat on the SHIPPED Judge + LevelFlow (transpiled). The original
end rule is reproduced alongside to show the hang it caused."""
from loadgd import load
ns = load("Judge", "LevelFlow")
Judge, LevelFlow, Arr, Dict = ns["Judge"], ns["LevelFlow"], ns["Arr"], ns["Dict"]
fails = 0
def check(name, ok, info=""):
    global fails
    print(("PASS  " if ok else "FAIL  ") + name + (f"  [{info}]" if info else ""))
    fails += 0 if ok else 1

def mk(notes, fail=True, dur=10.0):
    j = Judge()
    j.build(Arr([Dict({"t": t / 0.5, "k": k, "l": ln / 0.5}) for t, k, ln in notes]), 0.0, 0.5, -2.0)
    j.fail_enabled = fail
    f = LevelFlow()
    end_t = (j.notes[-1]["e"] if j.total else 0.0) + 1.5
    f.start(end_t)
    return j, f

def play(j, f, dur, hit=True, fps=60, limit=40.0, on_frame=None):
    """Frame loop. Song clock stops at `dur`, like the real Music node."""
    w, pressed, idx = 0.0, set(), 0
    while w < limit:
        w += 1.0 / fps
        ended = w >= dur
        t = f.game_time(min(w, dur), ended, int(w * 1e6))
        if hit:
            for n in j.notes:
                if n["i"] not in pressed and n["s"] == Judge.PENDING and abs(n["t"] - t) < 0.02:
                    pressed.add(n["i"]); idx += 1
                    j.press(idx, n["k"], t)
        j.update(t)
        r = f.check(j, t, ended)
        if r:
            return r, w
    return "", w

def original_finishes(j, dur, limit=40.0):
    end_t = j.notes[-1]["e"] + 1.5
    w = 0.0
    while w < limit:
        w += 1 / 60
        if min(w, dur) > end_t: return True
    return False

# the reported bug: the last note ends together with the song
j, f = mk([(8.0, 0, 0.0), (9.9, 1, 0.0)])
check("original rule: level ending with the song never finishes (bug reproduced)", not original_finishes(j, 10.0))
r, w = play(j, f, 10.0)
check("fixed: same level finishes with victory", r == "victory" and w < 11.5, f"{r} at {w:.2f}s")

j, f = mk([(9.0, 2, 1.0)])                    # hold ending exactly at the end of the song
r, w = play(j, f, 10.0)
check("hold note ending at the last sample completes and finishes", r == "victory" and j.notes[0]["s"] == Judge.DONE, f"{w:.2f}s")

j, f = mk([(9.0, 2, 3.0)])                    # hold drawn past the end of the song
r, w = play(j, f, 10.0)
check("hold longer than the song still finishes (held = completed)", r == "victory" and j.notes[0]["s"] == Judge.DONE, f"{w:.2f}s")

j, f = mk([(5.0, 0, 0.0), (12.0, 1, 0.0)])    # note placed after the song: unplayable
r, w = play(j, f, 10.0)
check("note beyond the song end is not counted as a miss", r == "victory" and j.n_miss == 0 and j.total == 1 and j.accuracy() == 1.0)

j, f = mk([(1.0, 0, 0.0)])
r, w = play(j, f, 30.0)
check("notes end long before the song: results 1.5 s after the last note", r == "victory" and 2.4 < w < 2.7, f"{w:.2f}s")

# defeat
notes = [(1.0 + i * 0.3, i % 4, 0.0) for i in range(40)]
j, f = mk(notes)
r, w = play(j, f, 20.0, hit=False)
check("third missed note ends the run (exactly 3 lives)", r == "defeat" and j.n_miss == 3 and j.lives == 0 and w < 4.0, f"after {j.n_miss} misses at {w:.2f}s")
j2, f2 = mk(notes)
for i, n in enumerate(j2.notes):
    if i >= 2: n["s"] = 1
j2.n_perf = 38
r2, w2 = play(j2, f2, 20.0, hit=False)
check("two mistakes leave one life and do not end the run", r2 == "victory" and j2.lives == 1 and j2.n_miss == 2, f"lives {j2.lives}")
j, f = mk(notes, fail=False)
r, w = play(j, f, 20.0, hit=False)
check("playtest / no-fail: same misses never lose", r == "victory")
j, f = mk(notes)
r, w = play(j, f, 20.0)
check("perfect run -> victory, full energy", r == "victory" and j.lives == 3 and j.n_perf == 40)
j, f = mk([(2.0, 0, 0.0), (3.0, 1, 0.0)])
r, w = play(j, f, 10.0, hit=False)
check("tiny level with nothing hit is a defeat, not a celebrated win", r == "defeat")
j, f = mk([(2.0, 0, 0.0)], dur=10.0)
for i in range(3): pass
# pause during the tail must not eat the tail
j, f = mk([(9.9, 1, 0.0)])
t = f.game_time(10.0, True, 1_000_000); f.resume(); t2 = f.game_time(10.0, True, 61_000_000)
check("pause during the tail: paused time is not counted", abs(t2 - 10.0) < 1e-6 and not f.check(j, t2, True))
raise SystemExit(1 if fails else 0)
