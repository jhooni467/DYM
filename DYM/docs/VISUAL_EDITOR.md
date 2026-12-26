# Visual editor (0.4.0)

## Data (all optional keys; older levels load unchanged)
`level.events[]`: `{id, type, track, layer, name, hidden, b, d, in, alpha, fade_in, fade_out, x, y,
scale, ...}`. `track` identifies a layer; a split layer has several clips with the same track.
`layer` is the stacking order, `in` the media seconds used before the clip. 0.3 events each get
their own layer on load.
`level.colors`: `{bg, lane, line, note, long, hit}` hex; empty `hit` = follow the notes.

## Media
- Images: copied and downscaled to 1600 px.
- GIF: decoded by `GifDecoder.gd` into PNG frames (max 300 frames, 640 px).
- MP4: `VideoFrames.gd` asks `android.media.MediaMetadataRetriever` for 12 frames per second
  (max 60 s, 640 px) and stores JPEGs. Muted by construction and exact on seek. Android only, so it
  cannot be tried on desktop. Motion is 12 fps; import of a long clip may take minutes.
- OGV: played by Godot, muted.

## Limits
200 clips per level. Text and effects always draw above the notes, backdrops below. One OGV video
per side of the notes. "Classic" as the default palette in Settings does not apply to new levels
(they start neutral); choose it per level under Colores.
