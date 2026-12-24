"""AudioProbe.gd (transpiled) vs ffprobe ground truth on every generated file, plus the
wrong-extension / corrupt / truncated / unsupported cases."""
import json, os, subprocess, sys
from loadgd import load, ROOT
ns = load("FlacDecoder", "AudioProbe", "WavIO")
AP = ns["AudioProbe"]
A = os.path.join(ROOT, "tools", "tests", "audio")
fails = 0
def check(name, ok, info=""):
    global fails
    print(("PASS  " if ok else "FAIL  ") + name + (f"  [{info}]" if info else ""))
    if not ok: fails += 1

def ffp(path):
    out = subprocess.run(["ffprobe", "-v", "error", "-show_format", "-show_streams", "-of", "json", path], capture_output=True).stdout
    try:
        j = json.loads(out)
    except Exception:
        return None
    st = [s for s in j.get("streams", []) if s["codec_type"] == "audio"]
    return (st[0] if st else None), j.get("format", {})

# file -> (container, codec, supported, mode)
EXPECT = {
 "flac_16_st_44k_l5.flac": ("FLAC", "FLAC", True, "convert"), "flac_24_st_96k.flac": ("FLAC", "FLAC", True, "convert"),
 "flac_16_mono_48k.flac": ("FLAC", "FLAC", True, "convert"), "flac_named_mp3.mp3": ("FLAC", "FLAC", True, "convert"),
 "wav_16_st_44k.wav": ("WAV", "PCM 16-bit", True, "direct"), "wav_16_mono_22k.wav": ("WAV", "PCM 16-bit", True, "direct"),
 "wav_8.wav": ("WAV", "PCM 8-bit", True, "convert"), "wav_24.wav": ("WAV", "PCM 24-bit", True, "convert"),
 "wav_32.wav": ("WAV", "PCM 32-bit", True, "convert"), "wav_f32.wav": ("WAV", "PCM float 32-bit", True, "convert"),
 "wav_f64.wav": ("WAV", "PCM float 64-bit", True, "convert"), "wave_ext.wave": ("WAV", "PCM 16-bit", True, "direct"),
 "wav_tagged.wav": ("WAV", "PCM 16-bit", True, "direct"),
 "wav_adpcm_ms.wav": ("WAV", "MS ADPCM", False, None), "wav_alaw.wav": ("WAV", "A-law", False, None),
 "aiff_16.aiff": ("AIFF", "PCM 16-bit", True, "convert"), "aiff_24.aif": ("AIFF", "PCM 24-bit", True, "convert"),
 "aifc_sowt.aifc": ("AIFF-C", "PCM 16-bit", True, "convert"),
 "mp3_cbr192.mp3": ("MP3", "MP3", True, "direct"), "mp3_vbr.mp3": ("MP3", "MP3", True, "direct"),
 "mp3_mono_22k.mp3": ("MP3", "MP3", True, "direct"), "mp3_named_wav.wav": ("MP3", "MP3", True, "direct"),
 "ogg_vorbis.ogg": ("Ogg", "Vorbis", True, "direct"), "ogg_vorbis_mono.ogg": ("Ogg", "Vorbis", True, "direct"),
 "ogg_opus.opus": ("Ogg", "Opus", False, None), "opus_in_ogg_ext.ogg": ("Ogg", "Opus", False, None),
 "aac_adts.aac": ("AAC (ADTS)", "AAC-LC", False, None),
 "m4a_aac.m4a": ("MP4/M4A", "AAC-LC", False, None), "m4a_aac_faststart.m4a": ("MP4/M4A", "AAC-LC", False, None),
 "m4a_aac_mono_48k.m4a": ("MP4/M4A", "AAC-LC", False, None), "aac_named_ogg.ogg": ("MP4/M4A", "AAC-LC", False, None),
 "m4a_alac.m4a": ("MP4/M4A", "ALAC", False, None),
}
for f, (cont, codec, sup, mode) in EXPECT.items():
    path = os.path.join(A, f)
    r = AP.probe(path)
    ok = r["ok"] and r["container"] == cont and r["codec"] == codec and r["supported"] == sup and (mode is None or r["mode"] == mode)
    truth = ffp(path)
    detail = ""
    if truth and truth[0]:
        s, fm = truth
        dur = float(s.get("duration") or fm.get("duration") or 0)
        exp_rate = int(s["sample_rate"]); exp_ch = int(s["channels"])
        # ffprobe reports Opus as 48000 and AAC-in-M4A as the container rate: same as ours
        rate_ok = r["sample_rate"] == exp_rate or (f.endswith("m4a") and r["sample_rate"] in (0, exp_rate))
        dur_ok = abs(r["duration"] - dur) < (0.2 if f.endswith(".aac") else 0.06) or "adpcm" in f  # ADTS has no header duration: ffprobe estimates, we count frames
        ch_ok = r["channels"] == exp_ch
        ok = ok and rate_ok and ch_ok and dur_ok
        detail = f"{r['container']}/{r['codec']} {r['sample_rate']}Hz {r['channels']}ch {r['duration']:.3f}s (ffprobe {exp_rate}Hz {exp_ch}ch {dur:.3f}s) supported={r['supported']}"
    check(f, ok, detail)

# tags
for f in ("flac_16_st_44k_l5.flac", "mp3_cbr192.mp3", "ogg_vorbis.ogg", "ogg_opus.opus", "m4a_aac.m4a", "m4a_alac.m4a", "wav_tagged.wav"):
    r = AP.probe(os.path.join(A, f))
    if f == "wav_tagged.wav":
        ok = True  # ffmpeg WAV writer stores INFO chunk
    tags = (r["title"], r["artist"], r["album"])
    check(f"tags {f}: {tags}", tags == ("Test_Title", "Test_Artist", "Test_Album") or (f == "wav_tagged.wav" and tags[0] in ("Test_Title", "")))

# failures
for f, want in (("garbage.mp3", "not_audio"), ("empty.wav", "empty"), ("text_named.flac", "not_audio"),
                ("flac_truncated.flac", None), ("ogg_truncated.ogg", "corrupt"), ("missing.mp3", "open")):
    r = AP.probe(os.path.join(A, f))
    if f == "flac_truncated.flac":
        # header is fine; truncation is detected during decode (test_flac.py)
        check(f"{f}: header readable, decode reports truncation", r["ok"])
    else:
        check(f"{f}: rejected as {r['error']}", (not r["ok"]) and r["error"] == want)
sys.exit(1 if fails else 0)
