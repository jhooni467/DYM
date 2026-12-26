class_name MediaProbe
extends RefCounted
## Identifies images and videos by their first bytes (portable, unit-tested). Godot can only play
## Ogg Theora video (.ogv); everything else is named so the message can say what it really is.

static func image_ext(h: PackedByteArray) -> String:
    if h.size() < 12:
        return ""
    if h[0] == 0x89 and h[1] == 0x50 and h[2] == 0x4E and h[3] == 0x47:
        return "png"
    if h[0] == 0xFF and h[1] == 0xD8 and h[2] == 0xFF:
        return "jpg"
    if h[0] == 0x52 and h[1] == 0x49 and h[2] == 0x46 and h[3] == 0x46 and h[8] == 0x57 and h[9] == 0x45 and h[10] == 0x42 and h[11] == 0x50:
        return "webp"
    return ""

## "ogv" (playable), or the name of an unplayable kind: "mp4", "webm", "ogg_audio", "unknown".
static func video_kind(h: PackedByteArray) -> String:
    if h.size() < 12:
        return "unknown"
    if h[0] == 0x1A and h[1] == 0x45 and h[2] == 0xDF and h[3] == 0xA3:
        return "webm"
    if h[4] == 0x66 and h[5] == 0x74 and h[6] == 0x79 and h[7] == 0x70:
        return "mp4"
    if h[0] == 0x4F and h[1] == 0x67 and h[2] == 0x67 and h[3] == 0x53:
        for i in range(h.size() - 7):
            if h[i] == 0x80 and h[i + 1] == 0x74 and h[i + 2] == 0x68 and h[i + 3] == 0x65 and h[i + 4] == 0x6F and h[i + 5] == 0x72 and h[i + 6] == 0x61:
                return "ogv"
        return "ogg_audio"
    return "unknown"

static func is_gif(h: PackedByteArray) -> bool:
    return h.size() >= 6 and h[0] == 0x47 and h[1] == 0x49 and h[2] == 0x46 and h[3] == 0x38

## Which frame of a frame sequence (MP4 / GIF) to show at media time t. times[i] = start of frame i.
## Looping wraps around; otherwise the last frame is held.
static func frame_index(times: Array, length: float, t: float, loop: bool) -> int:
    var n: int = times.size()
    if n == 0 or length <= 0.0:
        return -1
    var at: float = fposmod(t, length) if loop else clampf(t, 0.0, length)
    var lo := 0
    var hi: int = n - 1
    while lo < hi:
        var mid: int = (lo + hi + 1) >> 1
        if float(times[mid]) <= at + 0.00001:
            lo = mid
        else:
            hi = mid - 1
    return lo
