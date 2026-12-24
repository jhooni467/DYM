"""AudioProbe + WavIO.convert (shipped code) for every WAV / AIFF variant, compared sample by
sample with ffmpeg's own decode (documented rule: round to nearest, clamp to 16 bits)."""
import os, subprocess, struct, sys, tempfile, math
from loadgd import load, ROOT
ns = load("WavIO", "FlacDecoder", "AudioProbe")
W, AP, Dict = ns["WavIO"], ns["AudioProbe"], ns["Dict"]
A = os.path.join(ROOT, "tools", "tests", "audio")
tmp = tempfile.mkdtemp()
fails = 0
def check(name, ok, info=""):
    global fails
    print(("PASS  " if ok else "FAIL  ") + name + (f"  [{info}]" if info else ""))
    fails += 0 if ok else 1

def reference(path):
    """exact float64 samples from ffmpeg, then our rounding rule"""
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-f", "f64le", "-acodec", "pcm_f64le", "-"], capture_output=True, check=True).stdout
    return [max(-32768, min(32767, math.floor(v * 32768.0 + 0.5))) for v in struct.unpack("<%dd" % (len(raw) // 8), raw)]

for f in ["wav_8.wav", "wav_24.wav", "wav_32.wav", "wav_f32.wav", "wav_f64.wav", "aiff_16.aiff", "aiff_24.aif", "aifc_sowt.aifc"]:
    path = os.path.join(A, f)
    p = AP.probe(path)
    out = os.path.join(tmp, f + ".wav")
    r = W.convert(path, out, p["fmt"], Dict({"cancel": False, "progress": 0}))
    if not r["ok"]:
        check(f, False, r["error"]); continue
    b = open(out, "rb").read()
    got = list(struct.unpack("<%dh" % ((len(b) - 44) // 2), b[44:]))
    ref = reference(path)
    rate = struct.unpack_from("<I", b, 24)[0]; ch = struct.unpack_from("<H", b, 22)[0]
    worst = max((abs(x - y) for x, y in zip(got, ref)), default=99)
    check(f"{f:<16} -> 16-bit, {rate} Hz {ch}ch, {len(got)//ch} frames", len(got) == len(ref) and worst == 0 and rate == p["sample_rate"] and ch == p["channels"], f"max sample difference {worst}")

p = AP.probe(os.path.join(A, "wav_24.wav"))
r = W.convert(os.path.join(A, "wav_24.wav"), os.path.join(tmp, "c.wav"), p["fmt"], Dict({"cancel": True, "progress": 0}))
check("cancel flag aborts a conversion", not r["ok"] and r["error"] == "cancelled")
sys.exit(1 if fails else 0)
