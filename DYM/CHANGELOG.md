# DYM Beta 0.4.0 - changelog

**Not parsed or run in Godot, no APK built, nothing tried on a phone.** See docs/TEST_REPORT.md.

- Visual editor rebuilt around layers: one per element; select (also by tapping the preview),
  rename, hide, reorder, duplicate, delete. Layer timeline with trim, move, zoom and Split.
- One full-screen panel per element with its own live preview, confirm and cancel.
- Text panel rebuilt to fix the freeze; font, size, colour, alignment, outline, animations.
- Overlays: images, GIF (own decoder), MP4 (frames made by Android's decoder), OGV, text, effects.
- Custom colour picker (hue ring, square, HEX, RGB, saved and recent) and per-level colours.
- Fixed: lime / app colours appearing in levels (hit effects, holds, particles, confetti, backdrops).
- 3 lives instead of the energy bar, also in the editor playtest. New levels use a neutral palette.

# DYM Beta 0.3.0 - changelog

**This version has not been parsed or run in Godot, and no APK was built.** See docs/TEST_REPORT.md.

- Visual level editor (Notes | Visual): backdrops, own images, muted OGV video, effects, colour
  changes, text, images; timeline, drag on preview, property sheet, undo. See docs/VISUAL_EDITOR.md.
- New note design system (all tap and long designs), hit animation.
- Settings: real ON/OFF switches and selection cards with previews and palette swatches. Fixes the
  blank narrow "pills" (a 0.2.0 bug: text ellipsis made chip buttons ignore their label width).
- Scrolling: SwipeScroll (cards/buttons no longer block swipes), TouchSlider, Stepper instead of
  SpinBox, dialogs scroll when taller than the screen.
- Editor: persistent instructions removed, compact toolbar, snap is one button, bolder icons.
- WebM/Matroska files: the message now names the audio codec inside.
- New setting "Level visual effects". Existing levels open unchanged (events are a new, optional key).

# DYM Beta 0.2.0 - changelog

**Not yet parsed or run in Godot, and no APK was built.** Logic tests only: see docs/TEST_REPORT.md.

## Gameplay
- Fixed: a level ending together with its song never finished (empty screen).
- Victory sequence (banner, confetti, applause) and defeat sequence (pitch and volume sink, red shade).
- New energy bar so a run can be lost; can be turned off. The editor playtest cannot be lost.
  A defeat does not save a best score; a run with no note hit counts as a defeat.
- Fixed playtest rollback (new audio clock); resume no longer rewinds, it counts down.
- Input and hold handling rewritten and separated (InputRouter, Judge, TouchTracker).

## Audio
- FLAC, AIFF and 8/24/32-bit/float WAV import; format detection by contents; duplicate detection;
  progress and cancel. AAC, M4A and Opus are NOT supported.
- Automatic audio latency: per-output saved correction, change warning, microphone calibration,
  tap calibration fixed, manual slider. New permission: RECORD_AUDIO (used only during calibration).

## Interface
- Spanish (default for new installs) and English.
- Editor icon toolbar, hints and first-use guide. New tap and long note designs.
- Fixed Settings header / nav overlap and unreadable Metronome label.
- Loading layer and threaded audio load, later-starting transitions, fewer redraws.

# DYM Beta 0.1.2 - changelog

## What was and was NOT verified
**Verified (done in this environment):**
- ZIP layout: `project.godot`, `export_presets.cfg`, `icon.svg`, `scenes/`, `scripts/`, `assets/`
  are at the archive root, with no enclosing `DYM/` folder (checked with `unzip -l`).
- `tools/xref_check.py` (heuristic, not Godot): no tabs, indentation multiples of 4, balanced
  brackets, and every `Class.member` / autoload call resolves to a defined member. It was
  shown to fail on an injected bad call. This found and fixed one typing error in `FX.enter`.

**NOT verified - could not be done here:** there is no Godot binary, no network and no
GDScript parser in this environment, so a Godot 4.8 headless import, script parsing and the
Android debug export were NOT run. **No GDScript has been parsed by Godot; no APK exists.**
Run `./tools/validate_headless.sh /path/to/godot` (import + parse every script + debug
export) and treat its output, not this changelog, as the verdict.

## Godot 4.8 CI fixes

Godot's first headless import identified nullable-result inference in
TimelineView.note_at() and Store.get_level(). Their return values and receivers
are now explicitly typed as Variant. The CI validation runs the full project in
editor context so project autoloads (Settings, Store, Music) are available.
The Android APK is published only after project validation and export succeed.

## Changes in 0.1.2
1. ZIP now has the project at its root (delivered as `DYM-source.zip`). `.github/` and
   `.godot/` are excluded so the archive cannot interfere with your existing workflow.
2. `FX.enter(n, delay, dy)` now really fades and slides (it ignored `dy` before). Container
   children tween `position.y` around the position the container assigned (read after the first
   layout pass, refreshed on every `sort_children`, finishing exactly on it). Other controls tween
   `offset_top/offset_bottom`, so anchors still win. Untested at runtime.
3. Audio import path (reviewed end to end, code changes untested on a device):
   - Format sniffing now requires `RIFF....WAVE` for WAV (RIFF alone also matches WebP/AVI).
   - FLAC, M4A/AAC/MP4 and Opus are recognised and rejected with a specific message
     (including when they carry an ID3 tag).
   - The file is decoded from the bytes already in memory BEFORE anything is written, so a
     corrupt file leaves no stray file; the copy is then re-opened and its size compared.
   - This removes one full re-read of the file during import.
   Unchanged and still unverified on hardware: whether `DisplayServer.file_dialog_show` returns
   a `content://` URI that `FileAccess` can read on your Godot build/device (chunked reads and a
   permission-based fallback browser cover the known failure modes).
4. Added `tools/validate_headless.sh` and `tools/xref_check.py`.

# Earlier: DYM Beta 0.1.1 - changelog

**Nothing below has been compiled, run or tested.** There was no Godot editor, Android
device or network access in the environment where these changes were made. Treat every item
as "changed, awaiting your test", and use the checklist at the end.

## 1. Audio loading
Root cause: not reproducible here. Code inspection of the 0.1 import path found these
likely failure points, all addressed:
- `FileAccess.get_file_as_bytes()` on a `content://` URI relies on `get_length()`; some
  providers report 0 or short reads, which produced an empty buffer and a generic error.
  Now `Store.read_all_bytes()` reads in chunks until EOF (150 MB cap).
- The Android picker received a three-part extension/MIME filter whose mapping to SAF MIME types
  is uncertain and could hide files. Android now opens an unfiltered picker; files are
  validated by header bytes afterwards.
- If the native picker was unavailable, the fallback dialog could not browse storage (no
  permission requested). Fallback now requests READ_MEDIA_AUDIO / READ_EXTERNAL_STORAGE
  (declared in the export preset, requested only on this path) and opens an in-game browser.
- Failures were one generic message. Now distinct messages: unreadable/denied, empty, too
  large, unsupported format, corrupted MP3/OGG, WAV that is not 16-bit PCM, out of space.
  Details are logged to `user://import.log`.
- Display names from opaque SAF ids no longer show as junk; stored files use generated
  names, so spaces, symbols and non-Latin names are safe.
- The wizard saves a draft (`user://draft.json`) so the imported song and settings survive
  Android suspending/killing the app while the system picker is open. Decoded streams are
  cached in `Music` (no duplicate decoding) and freed when a song is deleted.

## 2. UI scale
Base viewport 540x1170 -> 420x910 (about 29% larger on every phone), taller buttons (56 px),
icon buttons 48-68, min font 14, wider card text, modal/nav widths now derived from the
viewport, safe-area insets recomputed on resize/rotation, editor header split into two rows.

## 3. Typography
Inter (SIL OFL 1.1, license in `assets/fonts/`): Regular 400, Bold 700, ExtraBold 800.
Titles >= 24 px ExtraBold, headings/buttons Bold, body Regular. Spanish accents supported.

## 4. Button animation (one system: `scripts/UI/FX.gd`)
Press = scale 0.94 + colour shift; release = springy settle; selection changes cross-fade
colours with a small pop; nav pill cross-fades and icon pops; disabled = dimmed style;
cards fade in staggered. All buttons built through `DUI.btn` / `DUI.icon_btn` get it.

## 5. Transitions
Pages slide + fade in the direction of travel while the old page is disabled at once;
overlays (editor, game, settings, wizard) rise in and sink out; modals scale + fade.
Rapid switching is guarded (`closing` flag, old pages are input-disabled).

## 6. Performance / accessibility
Tweens exist only during interaction; no per-frame UI animation. Settings > "Animations (off =
reduced motion)" makes every state change instant. Audio lives in one autoload and keeps
playing state independent of screens.

## Remaining limitations
- All of the above is untested (see top). No APK is provided.
- Android picker is unfiltered, so non-audio files are selectable and rejected afterwards.
- WAV must be 16-bit PCM; M4A/AAC, FLAC and Opus are unsupported.
- BPM detection is still an estimate (see README).
- The font and OFL license add about 1.8 MB.

## Test checklist (please run on a device)
1. Creator > New level > Select audio: MP3 with spaces/accents in the name, a WAV, an OGG,
   an unsupported file (expect a clear message), a file from Downloads and from a cloud app.
2. Kill the app while the picker is open, reopen > New level: the draft should be restored.
3. Create > editor > playtest > back; levels list > play > results.
4. Switch tabs quickly and press back repeatedly; toggle Settings > Animations off.
5. Check a tall phone, a small phone and a notch/cutout device.
