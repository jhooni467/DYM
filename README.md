# DYM — Draw Your Music

This repository stores the beta 0.1 Godot project in `DYM-source.zip`.

Every push to `main` or `master` triggers the **Build Android APK** workflow. It extracts the source bundle, imports it with Godot 4.8, exports a signed debug APK, and uploads it as the `DYM-debug-apk` artifact.

To open the project locally, extract `DYM-source.zip`; `project.godot` is at the archive root.

**Build status:** first automated export pending. This debug APK is for testing, not a Play Store release.