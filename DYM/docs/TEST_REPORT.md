# Test report (Beta 0.4.0)

## Run here (`bash tools/tests/run_all.sh`)
| Suite | What it covers |
|---|---|
| test_clock | old vs new song clock against a simulated audio device |
| test_judge | taps, double taps, bounce, chords, holds, cancel, lost release, pause, scoring |
| test_flow | level completion, victory, defeat, pause during the ending |
| test_flac / test_wav | decoding and conversion vs ffmpeg |
| test_probe | format detection and metadata vs ffprobe; corrupt and wrong extension |
| test_latency | chirp detection with noise, echo, silence |
| test_layers | split, trim, reorder, hide, rename data, migration |
| test_colors | a red/blue level draws no other hue in notes and feedback |
| test_media | GIF vs Pillow, MP4 validation, frame timing |
| test_route | output device priority |
| test_visual | event timing, seek = replay, colour fades, old levels, image/video identification |
| test_containers | WebM/Matroska codecs, cover art, float AIFF |
| check_i18n, xref_check | EN/ES completeness, cross-references |

These run the shipped logic files through `tools/gd2py.py`. They prove logic, **not** that Godot
parses the scripts or that engine APIs behave as assumed. Icons and note designs were also rendered
with a software rasteriser (`docs/preview/`, not Godot screenshots).

## NOT tested
- Godot parse / import / run, APK export, any Android device. No APK is provided.
- Every screen and layout, both languages on screen, transitions, performance.
- Touch delivery (including cancel), Android file picker and content:// URIs.
- Microphone calibration with real hardware, permission dialog, output device detection.
- Victory sound (synthesised, never listened to), confetti, defeat pitch effect.

Also untested: the whole visual editor UI, event rendering, video playback / muting / seeking,
image import on Android, swipe scrolling and the new switches and cards. Note and icon renders in
docs/preview are approximations, not Godot screenshots.

## First checks on your side
1. `bash tools/validate_headless.sh /path/to/godot` (import, parse, export). Fix or report errors first.
2. Play a level whose last note is at the very end of the song: results must appear.
3. Lose a level (miss about 13 notes in a row) and win one. The editor playtest cannot be lost.
4. Pause and resume mid-hold; playtest from the start of a song.
5. Import FLAC, WAV, MP3, OGG; try an M4A to see the message; time a long FLAC.
6. Calibrate by microphone and by tapping with the speaker, then with Bluetooth.
7. Check Settings, New level and the editor in Spanish and English on a small phone.
8. Swipe on Settings starting on a card, a button and a slider; open the Sync dialog and scroll it.
9. Visual mode: add each event type, drag text on the preview, playtest, pause, replay.
10. Import an .ogv video and confirm it is silent and the song stays in sync.

## 0.4.0 checks on the phone (none of these has been run)
11. Import an H.264 MP4 (short first, then 60 s). This is the riskiest part: it calls Android's
    decoder from GDScript. Note any error text and how long it takes.
12. Add three texts; edit each repeatedly; close the keyboard and tap the field again; press Back.
13. Split a plain background twice and give each part a colour; playtest across the cuts.
14. Set level colours to red and blue; tap, hold and miss notes. No other colour should appear.
15. Miss three notes: the run must end.
