"""The reported import error (Matroska/WebM) and real-world song files: cover art, float AIFF."""
import os, subprocess, tempfile, sys, struct, math
from loadgd import load
ns = load("FlacDecoder", "AudioProbe", "WavIO")
AP, FD, W, Dict = ns["AudioProbe"], ns["FlacDecoder"], ns["WavIO"], ns["Dict"]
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
tone = ["-f", "lavfi", "-i", "sine=frequency=440:duration=2:sample_rate=48000"]
for name, args, codec, video in (
        ("opus.webm", tone + ["-c:a", "libopus"], "Opus", False),
        ("vorbis.webm", tone + ["-c:a", "libvorbis"], "Vorbis", False),
        ("song.mka", tone + ["-c:a", "flac"], "FLAC", False),
        ("clip.webm", ["-f", "lavfi", "-i", "testsrc=size=64x36:rate=5:duration=1"] + tone + ["-c:v", "libvpx", "-c:a", "libopus", "-shortest"], "Opus", True)):
    r = AP.probe(ff(args, name))
    check(f"{name}: identified as WebM/Matroska with {codec}{' + video' if video else ''}, not playable",
          r["ok"] and not r["supported"] and r["container"] == "Matroska/WebM" and r["codec"] == codec and r["video"] == video, f"{r['codec']} video={r.get('video')}")
p = ff(tone + ["-c:a", "libopus"], "o.webm"); q = os.path.join(tmp, "fake.mp3"); os.rename(p, q)
r = AP.probe(q)
check("WebM renamed to .mp3 (the usual cause of the message) is named correctly", r["container"] == "Matroska/WebM" and r["codec"] == "Opus")

cover = ff(["-f", "lavfi", "-i", "testsrc2=size=1500x1500:duration=1:rate=1", "-frames:v", "1"], "cover.png")
tags = ["-metadata", "title=Cover", "-map", "0:a", "-map", "1:v", "-disposition:v", "attached_pic"]
flac = ff(tone + ["-i", cover] + tags + ["-c:a", "flac", "-c:v", "copy"], "art.flac")
r = AP.probe(flac); d = FD().run(flac, os.path.join(tmp, "a.wav"), Dict({"cancel": False, "progress": 0}))
check(f"FLAC with {os.path.getsize(cover)//1024} KB cover art: detected and decoded", r["supported"] and r["title"] == "Cover" and d["ok"] and d["frames"] == 96000)
mp3 = ff(tone + ["-i", cover] + tags + ["-c:a", "libmp3lame", "-c:v", "copy", "-id3v2_version", "3"], "art.mp3")
r = AP.probe(mp3)
check("MP3 with large cover art", r["supported"] and r["codec"] == "MP3" and abs(r["duration"] - 2.0) < 0.1, f"{r['codec']} {r['duration']:.2f}s")
aif = ff(tone + ["-c:a", "pcm_f32be", "-f", "aiff"], "f.aifc")
r = AP.probe(aif)
out = os.path.join(tmp, "f.wav")
c = W.convert(aif, out, r["fmt"], Dict({"cancel": False, "progress": 0})) if r["supported"] else {"ok": False}
ref = subprocess.run(["ffmpeg", "-v", "error", "-i", aif, "-f", "f64le", "-"], capture_output=True, check=True, timeout=60).stdout
ref = [max(-32768, min(32767, math.floor(v * 32768 + 0.5))) for v in struct.unpack("<%dd" % (len(ref)//8), ref)]
got = list(struct.unpack("<%dh" % ((os.path.getsize(out)-44)//2), open(out, "rb").read()[44:])) if c["ok"] else []
check("AIFF-C float (fl32) converts sample-exactly", got == ref, r["codec"])
sys.exit(1 if fails else 0)
