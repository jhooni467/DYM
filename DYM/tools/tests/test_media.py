"""GIF decoding vs Pillow, MP4 validation vs ffmpeg files, frame timing (shipped code).
The Android frame extraction itself cannot run here."""
import os, subprocess, tempfile, random
from PIL import Image, ImageDraw
from loadgd import load
ns = load("FlacDecoder", "AudioProbe", "GifDecoder", "MediaProbe")
G, AP, M, PBA, Arr = ns["GifDecoder"], ns["AudioProbe"], ns["MediaProbe"], ns["PackedByteArray"], ns["Arr"]
tmp = tempfile.mkdtemp()
fails = 0
def check(name, ok, info=""):
    global fails
    print(("PASS  " if ok else "FAIL  ") + name + (f"  [{info}]" if info else ""))
    fails += 0 if ok else 1
def ff(args, name):
    p = os.path.join(tmp, name)
    subprocess.run(["ffmpeg", "-v", "error", "-y"] + args + [p], check=True, timeout=90)
    return p

def decode(path):
    d = G()
    if not d.open(PBA(open(path, "rb").read())): return None, d.error
    frames = []
    while True:
        r = d.next()
        if r["done"]: break
        frames.append((bytes(r["rgba"]), r["delay"]))
    return frames, d.error

def compare(name, path):
    frames, err = decode(path)
    im = Image.open(path)
    ref = []
    for i in range(getattr(im, "n_frames", 1)):
        im.seek(i)
        ref.append((im.convert("RGBA").tobytes(), im.info.get("duration", 100) / 1000.0))
    worst = 0
    for (a, _), (b, _) in zip(frames or [], ref):
        for o in range(0, len(b), 4):
            if b[o + 3] == 255 and a[o:o + 4] != b[o:o + 4]: worst += 1
    ok = frames is not None and not err and len(frames) == len(ref) and worst == 0
    check(f"{name}: {len(ref)} frames identical to Pillow", ok, f"decoded {len(frames or [])}, wrong pixels {worst}, {err}")
    return frames

compare("ffmpeg testsrc GIF", ff(["-f", "lavfi", "-i", "testsrc2=size=96x72:rate=10:duration=1"], "a.gif"))
def pil_gif(name, **kw):
    fr = []
    for i in range(6):
        im = Image.new("RGBA", (60, 40), (0, 0, 0, 0))
        d = ImageDraw.Draw(im)
        d.rectangle([i * 8, 5, i * 8 + 14, 30], fill=(255, 40 * i, 0, 255)); d.ellipse([20, 10, 44, 34], fill=(0, 90, 255, 255))
        fr.append(im)
    p = os.path.join(tmp, name)
    fr[0].save(p, save_all=True, append_images=fr[1:], **kw)
    return p
f = compare("transparent GIF, disposal 2", pil_gif("b.gif", disposal=2, duration=120, loop=0))
check("frame delays read", f and all(abs(d - 0.12) < 1e-9 for _, d in f))
compare("transparent GIF, disposal 1", pil_gif("c.gif", disposal=1, duration=50))
noise = Image.effect_noise((200, 150), 90).convert("P")
p = os.path.join(tmp, "n.gif"); noise.save(p, interlace=True)
compare("interlaced noise GIF (large code table)", p)
open(os.path.join(tmp, "bad.gif"), "wb").write(open(p, "rb").read()[:900])
frames, err = decode(os.path.join(tmp, "bad.gif"))
check("truncated GIF reports an error instead of crashing", err != "" or not frames, err)
check("GIF signature", M.is_gif(PBA(open(p, "rb").read()[:16])))

v = ["-f", "lavfi", "-i", "testsrc=size=320x180:rate=15:duration=3"]
a = ["-f", "lavfi", "-i", "sine=duration=3"]
for name, args, codec in (("h264.mp4", v + a + ["-c:v", "libx264", "-c:a", "aac", "-shortest"], "avc1"),
                          ("silent.mp4", v + ["-c:v", "libx264"], "avc1"),
                          ("faststart.mp4", v + a + ["-c:v", "mpeg4", "-c:a", "aac", "-movflags", "+faststart", "-shortest"], "mp4v")):
    i = AP.video_info(ff(args, name))
    check(f"{name}: video track found", i["ok"] and i["codec"] == codec and (i["w"], i["h"]) == (320, 180) and abs(i["duration"] - 3.0) < 0.15, f"{i}")
good = os.path.join(tmp, "h264.mp4")
open(os.path.join(tmp, "cut.mp4"), "wb").write(open(good, "rb").read()[:os.path.getsize(good) // 2])
check("truncated MP4 rejected", not AP.video_info(os.path.join(tmp, "cut.mp4"))["ok"])
open(os.path.join(tmp, "junk.mp4"), "wb").write(b"\0\0\0\x18ftypmp42" + os.urandom(4000))
check("corrupted MP4 rejected", not AP.video_info(os.path.join(tmp, "junk.mp4"))["ok"])
check("audio-only M4A is not a video", not AP.video_info(ff(a + ["-c:a", "aac"], "a.m4a"))["ok"])
r = AP.probe(good)
check("audio importer still identifies an MP4 as MP4/AAC", r["container"] == "MP4/M4A" and r["codec"].startswith("AAC"))

times = Arr([i / 12 for i in range(36)])
check("frame index follows song time, loops and holds the last frame",
      [M.frame_index(times, 3.0, t, True) for t in (0, 1.0, 2.999, 3.0, 4.0)] == [0, 12, 35, 0, 12] and M.frame_index(times, 3.0, 9.0, False) == 35)
raise SystemExit(1 if fails else 0)
