# DYM — Draw Your Music

DYM is a Godot project. The repository is prepared to build an Android debug APK with Godot 4.8 and GitHub Actions.

## Add the project source

1. Download the prepared beta package.
2. Rename it to `DYM-source.zip`.
3. Upload that single ZIP file to the repository root (the same level as this README) and commit it to `main`.

The **Build Android APK** workflow automatically extracts the ZIP, imports the Godot project, exports the Android debug APK, and publishes it as the `DYM-debug-apk` artifact.

## Download the APK

Open the repository's **Actions** tab, select the latest successful **Build Android APK** run, and download the `DYM-debug-apk` artifact.

This is a debug APK for testing, not a Play Store release.