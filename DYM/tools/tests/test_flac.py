"""Decodes every FLAC test file with the SHIPPED FlacDecoder.gd (transpiled) and compares with
ffmpeg's decode (bit-exact for 16-bit; for 24-bit the documented 16-bit rounding is applied to
ffmpeg's exact 32-bit samples). Also checks corrupt / truncated / non-FLAC handling."""
import os, subprocess, sys, struct, time, tempfile
from loadgd import load, ROOT
ns = load("WavIO", "FlacDecoder", intdiv=None)
FD = ns["FlacDecoder"]; Dict = ns["Dict"]
A = os.path.join(ROOT, "tools", "tests", "audio")
tmp = tempfile.mkdtemp()
fails = 0

def ff(path, fmt):
    return subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-f", fmt, "-"], capture_output=True, check=True).stdout

def read_wav(p):
    b = open(p, "rb").read()
    assert b[:4] == b"RIFF" and b[8:12] == b"WAVE" and b[36:40] == b"data"
    rate, ch = struct.unpack_from("<IH", b, 24)[0], struct.unpack_from("<H", b, 22)[0]
    n = struct.unpack_from("<I", b, 40)[0]
    assert n == len(b) - 44, (n, len(b) - 44)
    return rate, ch, b[44:]

def check(name, ok, info=""):
    global fails
    print(("PASS  " if ok else "FAIL  ") + name + (f"  [{info}]" if info else ""))
    if not ok: fails += 1

for f in sorted(os.listdir(A)):
    if not f.startswith("flac_") or f.endswith(("corrupt.flac", "truncated.flac", "named_mp3.mp3")): continue
    path = os.path.join(A, f)
    info = FD.read_info(path)
    out = os.path.join(tmp, f + ".wav")
    job = Dict({"cancel": False, "progress": 0})
    t0 = time.time()
    r = FD().run(path, out, job)
    dt = time.time() - t0
    if not r["ok"]:
        check(f, False, "decode error " + r["error"]); continue
    rate, ch, pcm = read_wav(out)
    if info["bits"] == 16:
        ref = ff(path, "s16le")
    else:
        s32 = ff(path, "s32le")
        vals = struct.unpack("<%di" % (len(s32) // 4), s32)
        sh = 32 - info["bits"]  # ffmpeg left-aligns
        conv = []
        for v in vals:
            v >>= sh                                   # exact sample
            d = info["bits"] - 16
            q = (v + (1 << (d - 1))) >> d
            conv.append(max(-32768, min(32767, q)))
        ref = struct.pack("<%dh" % len(conv), *conv)
    ok = pcm == ref and rate == info["rate"] and ch == info["channels"] and r["frames"] == info["total"]
    check(f"{f:<34} {info['bits']}-bit {ch}ch {rate}Hz  {r['frames']} frames, bit-exact vs ffmpeg", ok, f"{dt:.2f}s python, progress={job['progress']}")

# tags
i = FD.read_info(os.path.join(A, "flac_16_st_44k_l5.flac"))
check("Vorbis-comment tags read from FLAC", (i["title"], i["artist"], i["album"]) == ("Test_Title", "Test_Artist", "Test_Album"))
i = FD.read_info(os.path.join(A, "flac_24_st_96k.flac"))
check("STREAMINFO: 24-bit / 96 kHz / stereo / 4.0 s", (i["bits"], i["rate"], i["channels"], round(i["duration"], 3)) == (24, 96000, 2, 4.0))

# failure modes (must fail, never "succeed")
for f, want in (("flac_corrupt.flac", {"crc", "corrupt"}), ("flac_truncated.flac", {"truncated", "corrupt"}),
                ("text_named.flac", {"not_flac"}), ("flac_named_mp3.mp3", None)):
    path = os.path.join(A, f)
    r = FD().run(path, os.path.join(tmp, "x.wav"), Dict({"cancel": False, "progress": 0}))
    if want is None:
        check(f"{f}: FLAC content under a wrong extension is still decoded", r["ok"])
    else:
        check(f"{f}: rejected ({r['error']})", (not r["ok"]) and r["error"] in want)
r = FD().run(os.path.join(A, "flac_16_st_44k_l5.flac"), os.path.join(tmp, "c.wav"), Dict({"cancel": True, "progress": 0}))
check("cancel flag aborts decoding", (not r["ok"]) and r["error"] == "cancelled")
r = FD().run(os.path.join(A, "missing.flac"), os.path.join(tmp, "m.wav"), Dict({"cancel": False, "progress": 0}))
check("missing file -> open error", (not r["ok"]) and r["error"] == "open")
sys.exit(1 if fails else 0)
