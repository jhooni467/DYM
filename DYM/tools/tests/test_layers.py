"""Layer / clip operations of the visual editor (shipped code)."""
from loadgd import load
ns = load("VisualEvents")
V, Arr, Dict = ns["VisualEvents"], ns["Arr"], ns["Dict"]
fails = 0
def check(name, ok, info=""):
    global fails
    print(("PASS  " if ok else "FAIL  ") + name + (f"  [{info}]" if info else ""))
    fails += 0 if ok else 1
def names(ev): return [r["track"] for r in V.tracks(ev)]

ev = Arr([])
a = V.add(ev, "text", 0.0); b = V.add(ev, "text", 0.0); c = V.add(ev, "effect", 0.0)
check("every new element gets its own layer, newest on top", names(ev) == [c["id"], b["id"], a["id"]] and [e["layer"] for e in ev] == [0, 1, 2])
check("two texts at the same time are both separate and reachable", len({a["track"], b["track"]}) == 2 and V.by_id(ev, a["id"]) is a)
V.move_layer(ev, a["track"], 1)
check("move layer up swaps one step", names(ev) == [c["id"], a["id"], b["id"]])
check("top layer cannot move further up", not V.move_layer(ev, c["track"], 1))
V.set_track(ev, b["track"], "hidden", True)
act = [x["e"]["id"] for x in V.active(ev, 1.0, 0.0, 0.5, 60.0)]
check("hidden layer is not drawn", b["id"] not in act and len(act) == 2)

# split a background three times: blue, red, image...
ev = Arr([])
bg = V.add(ev, "bg", 0.0); bg["preset"] = "solid"; bg["color"] = "0000ff"
spb, song = 0.5, 120.0
second = V.by_id(ev, V.split(ev, bg["id"], 32.0, spb, song))
second["color"] = "ff0000"
third = V.by_id(ev, V.split(ev, second["id"], 64.0, spb, song))
third["color"] = "00ff00"
t = V.tracks(ev)
check("split keeps one layer with three consecutive clips", len(t) == 1 and [(e["b"], e["d"]) for e in t[0]["clips"]] == [(0.0, 32.0), (32.0, 32.0), (64.0, 0.0)])
def col(sec):
    r = V.active(ev, sec, 0.0, spb, song * spb)
    return [x["e"]["color"] for x in r]
check("blue before the cut, red after, green last; exactly one at the cut", col(15.9) == ["0000ff"] and col(16.0) == ["ff0000"] and col(40.0) == ["00ff00"])
check("no fade dip at the cut", V.active(ev, 16.0, 0.0, spb, 60.0)[0]["a"] == 1.0 and V.active(ev, 15.999, 0.0, spb, 60.0)[0]["a"] == 1.0)
check("split outside or too close to an edge is refused", V.split(ev, bg["id"], 40.0, spb, song) == 0 and V.split(ev, bg["id"], 0.1, spb, song) == 0)

ev = Arr([]); v = V.add(ev, "video", 4.0); v["asset"] = "x.frames"; v["d"] = 16.0
w = V.by_id(ev, V.split(ev, v["id"], 10.0, spb, song))
check("split media keeps the reference and continues where it was", w["asset"] == "x.frames" and w["in"] == 3.0 and v["d"] == 6.0 and w["d"] == 10.0)
V.trim_left(w, 12.0, spb, song)
check("trimming the start keeps the end and shifts the media offset", w["b"] == 12.0 and w["d"] == 8.0 and w["in"] == 4.0)
dup = V.duplicate_clip(ev, v["id"])
check("duplicate goes to a new layer", len(V.tracks(ev)) == 2 and V.by_id(ev, dup)["track"] == dup)
V.remove_clip(ev, w["id"])
check("deleting one clip keeps the other clips of the layer", V.by_id(ev, v["id"]) != {} and V.by_id(ev, w["id"]) == {})

old = V.load_list(Arr([Dict({"id": 1, "type": "text", "b": 0.0, "layer": 0}), Dict({"id": 2, "type": "text", "b": 0.0, "layer": 0}),
                       Dict({"id": 3, "type": "video", "b": 0.0, "fit": "cover", "asset": "a.ogv"})]))
check("0.3 saves: each element gets its own layer", len(V.tracks(old)) == 3 and sorted(e["layer"] for e in old) == [0, 1, 2])
check("0.3 full-screen videos keep filling the screen", old[2].get("cover") is True and old[2]["x"] == 0.5)
raise SystemExit(1 if fails else 0)
