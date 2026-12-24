"""Visual event model and media identification (shipped code). Proves: state is a pure function of
time (so seek / pause / replay agree), old levels load unchanged, notes are never touched."""
import json, os, subprocess, tempfile
from loadgd import load
ns = load("VisualEvents", "MediaProbe")
V, M = ns["VisualEvents"], ns["MediaProbe"]
Arr, Dict, Color, PBA = ns["Arr"], ns["Dict"], ns["Color"], ns["PackedByteArray"]
fails = 0
def check(name, ok, info=""):
    global fails
    print(("PASS  " if ok else "FAIL  ") + name + (f"  [{info}]" if info else ""))
    fails += 0 if ok else 1

def ev(type_, i, beat, **kw):
    e = V.make(type_, i, beat); e.update(kw); return e
SPB, OFF, LEN = 0.5, 0.2, 60.0
events = Arr([ev("bg", 1, 0.0), ev("color", 2, 8.0, d=8.0, color="ff0000", target="bg", fade_in=1.0, fade_out=1.0),
              ev("text", 3, 8.0, text="Hola", d=4.0), ev("image", 4, 12.0, layer=5, d=4.0), ev("effect", 5, 12.0, layer=-1, d=2.0)])
def ids(t): return [a["e"]["id"] for a in V.active(events, t, OFF, SPB, LEN)]
s8 = OFF + 8 * SPB
check("nothing but the background before beat 8", ids(2.0) == [1])
check("events start exactly on their beat", ids(s8) == [1, 2, 3] and ids(s8 - 0.001) == [1])
check("layer order: effect(-1) < bg < ... < image(5)", ids(OFF + 12.5 * SPB) == [5, 1, 2, 4], str(ids(OFF + 12.5 * SPB)))
check("end is exclusive (text 4 beats)", 3 not in ids(OFF + 12 * SPB))
check("d <= 0 lasts to the end of the song", ids(LEN - 0.01) == [1])
base = Dict({"bg": Color("000000"), "note": Color("ffffff")})
mid = V.palette(base, V.active(events, s8 + 0.5, OFF, SPB, LEN))["bg"]
full = V.palette(base, V.active(events, s8 + 2.0, OFF, SPB, LEN))["bg"]
after = V.palette(base, V.active(events, s8 + 4.1, OFF, SPB, LEN))["bg"]
check("colour fades in smoothly, holds, then returns", abs(mid.r - 0.5) < 0.01 and full.r == 1.0 and after.r == 0.0, f"{mid.r:.2f} {full.r} {after.r}")
check("base palette is not modified", base["bg"].r == 0.0)
forward = [ids(t / 10) for t in range(0, 200)]
backward = [ids(t / 10) for t in range(199, -1, -1)][::-1]
check("seeking backwards gives the same state as playing forwards", forward == backward)
loaded = V.load_list(Arr([Dict({"id": 7.0, "type": "text", "b": 4.0, "d": 2.0, "size": 40.0, "text": "a"}), Dict({"type": "laser"}), Dict({"id": 8, "type": "image"})]))
check("JSON round trip: types restored, unknown events dropped, defaults filled",
      len(loaded) == 2 and loaded[0]["size"] == 40 and isinstance(loaded[0]["size"], int) and loaded[1]["front"] is True)
check("a level without events loads as empty", V.load_list(Arr([])) == [])
check("new ids never collide", V.next_id(events) == 6)
check("limit on the number of events", len(V.load_list(Arr([V.make("text", i, 0.0) for i in range(500)]))) == V.MAX_EVENTS)
a = V.text_anim(ev("text", 9, 0.0, anim_in="slide", anim_out="fade"), 0.0, 5.0)
b = V.text_anim(ev("text", 9, 0.0), 2.0, 2.0)
check("text animation: hidden at start, settled in the middle", a["a"] == 0.0 and a["dy"] > 0 and b["a"] == 1.0 and abs(b["scale"] - 1.0) < 1e-6)
check("particle noise is deterministic", V.noise(3, 5) == V.noise(3, 5) and 0 <= V.noise(3, 5) < 1)

tmp = tempfile.mkdtemp()
def make(args, name):
    p = os.path.join(tmp, name)
    subprocess.run(["ffmpeg", "-v", "error", "-y"] + args + [p], check=True, timeout=60)
    return PBA(open(p, "rb").read()[:8192])
src = ["-f", "lavfi", "-i", "testsrc=size=160x90:rate=10:duration=1"]
for ext, codec in (("png", []), ("jpg", []), ("webp", [])):
    h = make(src + ["-frames:v", "1"] + codec, "i." + ext)
    check(f"{ext} recognised", M.image_ext(h) == ext)
check("ogv (Theora) accepted", M.video_kind(make(src + ["-c:v", "libtheora"], "v.ogv")) == "ogv")
check("ogv with an audio track accepted (audio is muted at playback)", M.video_kind(make(src + ["-f", "lavfi", "-i", "sine=duration=1", "-c:v", "libtheora", "-c:a", "libvorbis"], "a.ogv")) == "ogv")
check("mp4 named as mp4, not accepted", M.video_kind(make(src + ["-c:v", "mpeg4"], "v.mp4")) == "mp4")
check("webm named as webm", M.video_kind(make(src + ["-c:v", "libvpx"], "v.webm")) == "webm")
check("an Ogg audio file is not a video", M.video_kind(make(["-f", "lavfi", "-i", "sine=duration=1", "-c:a", "libvorbis"], "s.ogg")) == "ogg_audio")
raise SystemExit(1 if fails else 0)
