class_name VideoFrames
extends RefCounted
## MP4 support on Android. Godot cannot decode MP4, so the phone's own decoder
## (android.media.MediaMetadataRetriever, reached through Godot's JavaClassWrapper) turns the clip
## into a muted sequence of JPEG frames once, at import. Playback then just shows the frame for the
## current song time, so preview, playtest, pause and seek are exact and no video audio exists.
## Needs an Android device to verify: it cannot run on desktop.

const FPS := 12.0
const MAX_SECONDS := 60.0
const MAX_SIDE := 640
const OPTION_CLOSEST := 3

static func available() -> bool:
    return OS.get_name() == "Android" and Engine.has_singleton("AndroidRuntime") and Engine.has_singleton("JavaClassWrapper")

## Coroutine. Writes out_dir/00000.jpg ... and returns {"ok", "count", "w", "h"}.
## ctl: {"cancel": bool, "progress": 0..1}
static func extract(tree: SceneTree, mp4_path: String, out_dir: String, duration: float, ctl: Dictionary) -> Dictionary:
    var fail := {"ok": false, "count": 0, "w": 0, "h": 0}
    var wrapper = Engine.get_singleton("JavaClassWrapper")
    var retriever_class = wrapper.wrap("android.media.MediaMetadataRetriever")
    var format_class = wrapper.wrap("android.graphics.Bitmap$CompressFormat")
    var bitmap_class = wrapper.wrap("android.graphics.Bitmap")
    var stream_class = wrapper.wrap("java.io.FileOutputStream")
    if retriever_class == null or format_class == null or bitmap_class == null or stream_class == null:
        return fail
    var retriever = retriever_class.MediaMetadataRetriever()
    if retriever == null:
        return fail
    retriever.setDataSource(ProjectSettings.globalize_path(mp4_path))
    var jpeg = format_class.valueOf("JPEG")
    var count := int(minf(duration, MAX_SECONDS) * FPS)
    var written := 0
    var missed := 0
    var width := 0
    var height := 0
    for i in maxi(count, 1):
        if ctl.get("cancel", false):
            break
        var frame = retriever.getFrameAtTime(int(float(i) * 1000000.0 / FPS), OPTION_CLOSEST)
        var file := "%s/%05d.jpg" % [out_dir, written]
        if frame != null:
            var fw := int(frame.getWidth())
            var fh := int(frame.getHeight())
            if maxi(fw, fh) > MAX_SIDE:
                var k := float(MAX_SIDE) / float(maxi(fw, fh))
                var small = bitmap_class.createScaledBitmap(frame, maxi(int(fw * k), 2), maxi(int(fh * k), 2), true)
                frame.recycle()
                frame = small
            width = int(frame.getWidth())
            height = int(frame.getHeight())
            var out = stream_class.FileOutputStream(ProjectSettings.globalize_path(file))
            if out != null:
                frame.compress(jpeg, 82, out)
                out.close()
            frame.recycle()
        if FileAccess.file_exists(file):
            written += 1
        elif written > 0:
            # a frame the decoder could not give: repeat the previous one to keep the timing
            DirAccess.copy_absolute("%s/%05d.jpg" % [out_dir, written - 1], file)
            written += 1
            missed += 1
        else:
            missed += 1
        ctl["progress"] = float(i + 1) / float(maxi(count, 1))
        if missed > 8 and missed * 3 > i:
            break
        await tree.process_frame
    retriever.release()
    if ctl.get("cancel", false) or written == 0 or missed * 3 > written or width == 0:
        return fail
    var check := Image.load_from_file("%s/00000.jpg" % out_dir)     # never report a broken import as success
    if check == null or check.is_empty():
        return fail
    return {"ok": true, "count": written, "w": width, "h": height}
