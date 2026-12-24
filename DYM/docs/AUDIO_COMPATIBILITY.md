# Audio compatibility (Beta 0.3.0)

Formats are identified by file contents, never by extension. **No format has been tested inside
Godot or in an exported APK.** "Logic verified" means the shipped GDScript was transpiled to Python
and compared with ffmpeg / ffprobe on generated files (`tools/tests/run_all.sh`).

| Format | State | How it plays | Logic verified | Godot / Android |
|---|---|---|---|---|
| FLAC (mono/stereo, 16 and 24-bit, 22-96 kHz) | Implemented | GDScript decoder -> 16-bit WAV cache | Bit-exact vs ffmpeg; corrupt, truncated, fake rejected | Untested |
| WAV PCM 16-bit | Implemented | Direct (AudioStreamWAV) | Header/duration vs ffprobe | Untested |
| WAV 8/24/32-bit, float 32/64 | Implemented | Converted to 16-bit cache | Sample-exact vs ffmpeg | Untested |
| AIFF / AIFF-C (16, 24, sowt) | Implemented | Converted to 16-bit cache | Sample-exact vs ffmpeg | Untested |
| MP3 (CBR, VBR, mono, ID3) | Implemented | Godot decoder | Detection/duration vs ffprobe | Untested |
| Ogg Vorbis | Implemented | Godot decoder | Detection/duration vs ffprobe | Untested |
| AAC (ADTS) | **Not supported** | rejected with a message | Identified correctly | - |
| M4A (AAC) | **Not supported** | rejected with a message | Identified correctly | - |
| M4A (ALAC) | **Not supported** | rejected with a message | Identified correctly | - |
| Opus / Ogg Opus | **Not supported** | rejected with a message | Identified correctly | - |
| WebM / Matroska (Opus, Vorbis, FLAC...) | **Not supported** | rejected, codec named | Identified correctly, also when renamed .mp3 | the old message was seen on your device |

AAC, M4A and Opus were required ("High") and are missing: they need a native decoder, which could
not be built here (no network, Android SDK or NDK). See `NATIVE_DECODER_PLAN.md`.

## Quality and limits
- The original file is stored unchanged. No lossy re-encoding.
- Sample rate and channel count are preserved. Bit depths above 16 are rounded to 16 bits
  (AudioStreamWAV cannot play more).
- Decoded PCM is held in RAM during play (about 10 MB per minute of 44.1 kHz stereo).
  Limit 200 MB (about 19 minutes); longer songs are refused with a message.
- FLAC decoding in GDScript is slow. It runs once, on a worker thread, with progress and cancel.
  Device speed is not measured; expect tens of seconds, possibly minutes, for a long song on a
  low-end phone.
- More than 2 channels: rejected.

Cover art in FLAC/MP3 and float AIFF are covered by `test_containers.py`.
