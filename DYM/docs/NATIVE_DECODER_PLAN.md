# Plan for AAC, M4A and Opus (not implemented)

Recommended: a small Godot Android plugin (v2, AAR) that uses the platform decoders
`MediaExtractor` + `MediaCodec`. No third-party codec libraries, so no extra licences and no
per-ABI native binaries.

1. Java method `decodeToWav(inputPath, outputPath) -> error code`, run off the main thread,
   streaming 16-bit PCM to disk (bounded memory), with progress and cancel.
2. In `AudioProbe`, mark AAC/Opus as `supported`, `mode = "convert"` only when the plugin singleton
   exists; in `AudioLoader.convert_file` call it. The cache, limits and UI already handle the rest.
3. Needs a Gradle build (`gradle_build/use_gradle_build=true`), Android SDK and a device.
4. ALAC has no guaranteed platform decoder: verify on target devices before claiming it.
5. Check encoder delay / priming trimming for AAC and Opus, or note timing will shift by tens of ms.
