"""Input / hold / double-tap scenarios on the SHIPPED GDScript (TouchTracker, Judge, InputRouter),
transpiled to Python. Model tests: they prove the logic, not Godot API usage or Android delivery."""
from loadgd import load
ns = load("TouchTracker", "Judge", "InputRouter")
Judge, TouchTracker, InputRouter = ns["Judge"], ns["TouchTracker"], ns["InputRouter"]
Arr, Dict = ns["Arr"], ns["Dict"]

SPB = 0.5  # 120 BPM
def note(beat, lane, ln=0.0): return Dict({"t": beat, "k": lane, "l": ln})
def router(notes, frm=-2.0):
    r = InputRouter()
    r.judge.build(Arr(notes), 0.0, SPB, frm)
    return r
def us(t): return int(t * 1e6)

results = []
def check(name, cond, info=""):
    results.append((name, bool(cond), info))
    print(("PASS  " if cond else "FAIL  ") + name + (f"   [{info}]" if info else ""))

def S(r, i): return r.judge.notes[i]["s"]
J = Judge

# 1. single tap: perfect / good / miss
r = router([note(4, 0), note(6, 1), note(8, 2)])            # t = 2.0, 3.0, 4.0
x = r.on_down(0, 0, us(2.02), 2.02); r.on_up(0, us(2.1), 2.1, False)
check("single tap on time = PERFECT", x["kind"] == "hit" and x["perfect"] and r.judge.n_perf == 1)
x = r.on_down(0, 1, us(3.12), 3.12); r.on_up(0, us(3.2), 3.2, False)
check("single tap 120 ms late = GOOD", x["kind"] == "hit" and not x["perfect"] and r.judge.n_good == 1)
r.judge.update(4.17)
check("no tap -> MISS after 160 ms, combo reset", S(r, 2) == J.MISSED and r.judge.n_miss == 1 and r.judge.combo == 0)

# 2. late-edge determinism: press at +0.159 hits, +0.161 empty, regardless of update() timing
r = router([note(4, 0)])
x = r.on_down(0, 0, us(2.159), 2.159)
check("press at +159 ms still hits (window = miss time)", x["kind"] == "hit")
r = router([note(4, 0)])
x = r.on_down(0, 0, us(2.161), 2.161)
check("press at +161 ms does not hit (no frame-phase race)", x["kind"] == "empty")

# 3. rapid double tap, same lane, two close notes: both hit IN ORDER
r = router([note(4, 0), note(4.25, 0)])                      # t = 2.0, 2.125
a = r.on_down(0, 0, us(2.115), 2.115); r.on_up(0, us(2.13), 2.13, False)
b = r.on_down(0, 0, us(2.250), 2.250)
check("fast double tap hits both notes in order", S(r, 0) == J.HIT and S(r, 1) == J.HIT, f"states {S(r,0)},{S(r,1)}")
check("second press flagged as double-tap", b["double"] and not a["double"] and r.doubles == 1)

# 4. bounce / duplicate suppression
r = router([note(4, 0), note(4.01, 0)])
r.on_down(0, 0, us(2.000), 2.000)
x = r.on_down(1, 0, us(2.015), 2.015)
check("same-lane press 15 ms later = bounce, ignored", x["kind"] == "ignored" and r.ignored == 1)
r = router([note(4, 0)])
r.on_down(0, 0, us(2.0), 2.0)
x = r.on_up(7, us(2.05), 2.05, False)
check("up for an unknown pointer is ignored", x["kind"] == "none")

# 5. multitouch chord (different lanes at once)
r = router([note(4, 0), note(4, 1), note(4, 3)])
for idx, ln in ((0, 0), (1, 1), (2, 3)): r.on_down(idx, ln, us(2.0 + idx * 0.001), 2.0)
check("3-finger chord hits 3 notes", r.judge.n_perf == 3 and r.judge.combo == 3)

# 6. holds
def hold_game(): return router([note(4, 1, 4.0)])            # head 2.0 s, end 4.0 s
r = hold_game()
r.on_down(0, 1, us(2.0), 2.0)
r.judge.update(3.0)
check("hold: head hit, state HOLDING while pressed", S(r, 0) == J.HOLDING)
r.judge.update(4.0)
check("hold kept to the end completes (+100)", S(r, 0) == J.DONE and r.judge.score >= 100 + 300)
r.on_up(0, us(4.05), 4.05, False)
check("late release after completion changes nothing", S(r, 0) == J.DONE and r.judge.n_miss == 0)

r = hold_game(); r.on_down(0, 1, us(2.0), 2.0)
x = r.on_up(0, us(3.9), 3.9, False)
check("release 100 ms before end completes (tail leniency 150 ms)", x["kind"] == "done" and S(r, 0) == J.DONE)

r = hold_game(); r.on_down(0, 1, us(2.0), 2.0); r.on_up(0, us(3.0), 3.0, False)
check("early release -> LIFTED (grace), not an instant miss", S(r, 0) == J.LIFTED and r.judge.n_miss == 0)
r.judge.update(3.11)
check("early release not re-pressed -> MISS after grace", S(r, 0) == J.MISSED and r.judge.n_miss == 1)

r = hold_game(); r.on_down(0, 1, us(2.0), 2.0); r.on_up(0, us(3.0), 3.0, False)
r.judge.update(3.05)
x = r.on_down(0, 1, us(3.07), 3.07)
check("finger bounce (70 ms) re-press resumes the hold", x["kind"] == "rehold" and S(r, 0) == J.HOLDING)
sc = r.judge.score
r.judge.update(4.0)
check("resumed hold completes normally, no double scoring", S(r, 0) == J.DONE and r.judge.score == sc + 100 and r.judge.n_miss == 0)

r = hold_game(); r.on_down(0, 1, us(2.0), 2.0); r.on_up(0, us(3.0), 3.0, True)   # touch-cancel
r.judge.update(3.2)
check("touch-cancel gets the longer 250 ms grace (still alive at +200 ms)", S(r, 0) == J.LIFTED)
x = r.on_down(0, 1, us(3.22), 3.22)
check("...and can be resumed after a cancel", x["kind"] == "rehold")

r = hold_game(); r.on_down(0, 1, us(2.0), 2.0); r.on_up(0, us(3.0), 3.0, False)
x = r.on_down(0, 2, us(3.05), 3.05)
check("re-press in ANOTHER lane does not resume the hold", x["kind"] == "empty" and S(r, 0) == J.LIFTED)

# 7. lost release (no up event ever arrives): must not complete for free, must not stay stuck
r = hold_game(); r.on_down(0, 1, us(2.0), 2.0)
x = r.on_down(0, 1, us(3.0), 3.0)   # same pointer index down again = its up was lost
check("down on a pointer that is still down: stale hold released, then resumed by the new press", x["kind"] == "rehold" and S(r, 0) == J.HOLDING and len(r.tracker.active) == 1)
r = hold_game(); r.on_down(0, 1, us(2.0), 2.0)
r.on_pause(); r.judge.resume_grace(3.0)
check("pause during a hold: no touches left, hold waits for a re-press", S(r, 0) == J.LIFTED and not r.judge.holds and not r.tracker.active)
r.judge.update(3.5)
check("...still alive 0.5 s after resume", S(r, 0) == J.LIFTED)
r.judge.update(3.7)
check("...but never auto-completes for free: missed if not re-pressed", S(r, 0) == J.MISSED)
r = hold_game(); r.on_down(0, 1, us(2.0), 2.0); r.on_pause(); r.judge.resume_grace(3.0)
x = r.on_down(0, 1, us(3.3), 3.3)
check("pause during a hold: re-press after resume continues it", x["kind"] == "rehold" and S(r, 0) == J.HOLDING)

# 8. a lifted hold that is never re-pressed is resolved by the frame loop (never stuck, never free)
r = hold_game(); r.on_down(0, 1, us(2.0), 2.0); r.on_up(0, us(3.0), 3.0, False)
t = 3.0
while t < 4.6:
    t += 1 / 60; r.judge.update(t)
check("lifted hold never re-pressed ends as MISS exactly once (not stuck, not free)", S(r, 0) == J.MISSED and r.judge.n_miss == 1 and not r.judge.lifted and not r.judge.holds)

# 9. two holds, two fingers, independent
r = router([note(4, 0, 4.0), note(4, 3, 2.0)])
r.on_down(0, 0, us(2.0), 2.0); r.on_down(1, 3, us(2.0), 2.0)
r.on_up(1, us(3.0), 3.0, False)
r.judge.update(3.0)
check("two simultaneous holds are tracked per pointer", S(r, 0) == J.HOLDING and S(r, 1) == J.DONE)

# 10. note ids unique -> erase by value cannot remove an identical twin
r = router([note(4, 0, 2.0), note(4, 0, 2.0)])
check("identical twin notes get distinct ids", r.judge.notes[0]["i"] != r.judge.notes[1]["i"])

# 11. score parity with the original formula (rules unchanged)
r = router([note(4 + i, 0) for i in range(12)])
for i in range(12):
    t = 2.0 + i * 0.5; r.on_down(0, 0, us(t), t); r.on_up(0, us(t + 0.05), t + 0.05, False)
exp, combo = 0, 0
for i in range(12):
    combo += 1; exp += int(300.0 * (1.0 + min(combo // 10, 10) * 0.1))
check("combo multiplier / scoring identical to the original rules", r.judge.score == exp, f"{r.judge.score}=={exp}")

# 12. burst of 8 taps per second in 4 lanes, all registered (no missed inputs)
r = router([note(4 + i * 0.5, i % 4) for i in range(16)])
for i in range(16):
    t = 2.0 + i * 0.25; r.on_down(i % 10, i % 4, us(t + 0.01), t + 0.01); r.on_up(i % 10, us(t + 0.04), t + 0.04, False)
check("16-note burst (4 taps/s, 4 lanes) all registered", r.judge.n_perf == 16 and r.judge.n_miss == 0 and r.ignored == 0)

bad = [n for n, ok, _ in results if not ok]
print(f"\n{len(results) - len(bad)}/{len(results)} passed")
raise SystemExit(1 if bad else 0)
