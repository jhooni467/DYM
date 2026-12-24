# DYM - Draw Your Music (Beta 0.3.0)

Native Android rhythm game made with **Godot (GDScript, Compatibility renderer)**.
One gameplay pack: **Tiles** (4 lanes, tap + long notes) and a full level editor.

> **Status: not yet parsed or run in Godot; no APK.** See `docs/TEST_REPORT.md` for what was
> verified, `docs/AUDIO_COMPATIBILITY.md` for formats. Logic tests: `bash tools/tests/run_all.sh`.

## Open and run
1. Install Godot 4.6 or newer (Standard, not .NET). Targeted at 4.8.
2. Run `bash tools/fetch_fonts.sh` once to download the pinned Inter 4.0 OTF files (SIL OFL 1.1).
3. Open `project.godot`, let it import, press F5 (desktop test: mouse = touch).

GitHub Actions runs the same font bootstrap automatically before importing the project.

## Build the APK locally
1. Install Android SDK (platform-tools, build-tools, platforms;android-35), JDK 17.
2. Editor Settings > Export > Android: set SDK path, JDK path, debug keystore.
3. Download export templates (Editor > Manage Export Templates).
4. Project > Export > Android > Export Project (APK, `gradle_build` is off).

## Build with GitHub Actions
Push to GitHub. `.github/workflows/android.yml` downloads the Godot editor and
templates from `godotengine/godot-builds`, creates a debug keystore and exports
`DYM-debug.apk` as a workflow artifact. Run it manually to choose the Godot
version (default `4.8-stable`; if that tag does not exist yet use e.g. `4.6.2-stable`).
If the export complains about the Android build-tools version, change
`build-tools;35.0.1` in the workflow to the version named in the error.
No signing keys are included; release signing is left to you (use secrets).

## Layout
- `scripts/Core` App shell, navigation, settings (Core)
- `scripts/UI` pages, design helpers (DUI), icons drawn in code
- `scripts/Audio` Music (clock + playback), AudioLoader
- `scripts/BPM` BpmAnalyzer
- `scripts/Storage` Store (levels, songs), FilePicker (SAF)
- `scripts/Gameplay` TilesGame; `scripts/Editor` TilesEditor, TimelineView
- Screens are built in code, so `scenes/` only has `Main.tscn`.

## How key systems work
- **Audio sync**: judging uses `AudioStreamPlayer.get_playback_position() +
  AudioServer.get_time_since_last_mix() - AudioServer.get_output_latency()`,
  made monotonic, minus the user latency setting. Not frame delta.
- **File import**: `DisplayServer.file_dialog_show` (Godot 4.6+ uses the Storage
  Access Framework, ACTION_OPEN_DOCUMENT, no storage permission). The returned
  `content://` URI is read with `FileAccess` and copied to `user://songs/`.
  The format is detected from file header bytes. WAV must be 16-bit PCM.
- **BPM**: GDScript cannot decode MP3/OGG to PCM, so the song is played silently
  at 3x speed through an `AudioEffectCapture` bus (first ~75 s), then onset flux +
  autocorrelation estimates BPM and first-beat offset. Shows confidence and
  half/double alternatives. It is an estimate; always verify with the metronome.
- **No note auto-generation** (separate feature, intentionally not in this beta).

## Known limitations / to verify on device
- Never compiled; the SAF picker, capture-based analysis and audio latency need real-device testing.
- Detection takes up to ~25 s and handles one constant tempo only.
- Customization is limited to 3 note/lane skins, theme, particles, beat pulse, animations.
- Editor has no box-select; selection is by tapping notes.
- Only Tiles exists; no online features.
