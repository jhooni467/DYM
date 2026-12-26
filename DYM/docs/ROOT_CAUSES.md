# Root causes and fixes

Found by reading the code; reproduced in model tests where noted. Not reproduced on a device.

## Level never finishes (empty screen at the end)
The run ended only when `t > last_note_end + 1.5`, but the song clock stops at the song duration.
A last note within 1.5 s of the end of the song could never satisfy it. Reproduced in
`test_flow.py`. Fix: `LevelFlow` keeps game time running after the audio ends, gives every note a
verdict and always finishes; `Music` also force-stops a player that does not report the end.

## Playtest rollback
1. The silent lead-in used wall time without output latency; audio time subtracts it, so the song
   start jumped back by about that latency (`test_clock.py`: -79.5 ms at 90 ms latency).
2. Every resume / seek restarted at `position - latency`: the same backward jump.
3. Resume rewound the song 1.5 s but kept judged notes judged, so notes vanished and reappeared.
4. Scrubbing while playing restarted the audio on every drag event from a stale start time.
5. The editor timeline kept running under the playtest (double clicks, extra redraws).
Fix: `AudioClock` (dead-reckoned, rate-steered, never steps back), countdown resume without
rewind, pause while scrubbing, timeline disabled during playtest.

## Input and holds
- Lost releases (pause, focus loss) left holds stuck or completed them for free.
- Touch-cancel counted as a deliberate release.
- The closest note was chosen, so a fast double tap could skip a note; now the earliest one.
- The late window could be 0.16 or 0.18 s depending on frame timing; now always 0.16 s.
- Early release now has a grace period (100 ms, 250 ms after touch-cancel) to re-press.

## Settings header crowded / nav overlapping
`App._chrome()` re-added the brand, gear and nav bar above open overlays whenever a visual setting
changed. They are now always placed below overlays.

## Latency counted twice
Tap calibration stored the whole delay although the clock already subtracts the latency Android
reports. It now stores only the remainder, and the beeps are 1 s apart (Bluetooth can exceed the
old 250 ms window).

## Blank narrow pill buttons (introduced in 0.2.0)
`DUI.btn()` enabled text ellipsis on every button. In Godot that drops the label from the minimum
width, so chips (language, theme, designs, snap) collapsed to empty vertical pills.

## Screens that would not scroll
PanelContainer, Button and plain Control default to `mouse_filter = STOP`, so a swipe starting on
them never reached the ScrollContainer; HSlider and SpinBox consumed it; dialogs had no scroll.

## "Matroska/WebM files are not supported"
The check reads the Matroska signature, so the selected file really was WebM (commonly Opus from a
downloader, sometimes named .mp3). It is not one of the five supported formats and is still not
playable; the message now says what is inside and what to do.

## 0.4.0
- **Green / lime in levels:** the palettes carried a lime `fx` colour used by hit rings, flashes,
  particles, holds and glow, which colour events could not change; confetti, victory banner and two
  backdrops hardcoded lime. All level colours now come from `LevelColors`; feedback follows the notes.
- **MP4 failing:** rejected on purpose, as Godot only decodes Theora.
- **Text editor freezing (from reading the code, not reproduced):** the sheet moved when the field
  got focus, so controls shifted under the finger; and a focused field did not reopen a closed
  keyboard until something else took focus.
- **Only one element reachable:** the timeline had one row per type, so same-type clips were drawn
  on top of each other, and the preview could not select anything.
