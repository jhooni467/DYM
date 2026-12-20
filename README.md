# DYM — Draw Your Music

DYM is a mobile music game built with Godot. The repository keeps the Beta 0.1.2 source package in `source_bundle/` as split Base64 parts so the project can be restored by GitHub Actions without committing generated build files.

## Build Android APK

The **Build Android APK** workflow runs on pushes to `main` that change the source bundle, CI helpers, or workflow. It can also be started manually from the Actions tab.

The workflow:
1. Reassembles and verifies the compressed source archive.
2. Applies the focused Godot 4.8 nullability fixes in `ci/apply_dym_ci_fixes.py`.
3. Runs the static cross-reference check and restores the pinned Inter 4.0 Regular, Bold and ExtraBold fonts.
4. Imports the project and opens it in Godot's headless editor context so the project autoload singletons are available during script parsing.
5. Exports and validates an Android debug APK.

## Download the APK

Open the repository's **Actions** tab, choose the latest successful **Build Android APK** run, and download the `DYM-debug-apk` artifact.

The APK is a debug build for device testing, not a Play Store release.

## Restore the source locally

From the repository root, reassemble and extract the source:

```bash
cat source_bundle/part*.b64 | base64 --decode | tar -xJ
bash tools/fetch_fonts.sh
```

Then open the extracted folder containing `project.godot` in Godot 4.8 or compatible Godot 4.x.
