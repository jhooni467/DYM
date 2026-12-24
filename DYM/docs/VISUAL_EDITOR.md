# Visual editor

Levels get an optional `events` list; nothing else in the save format changed.
Each event: `{id, type, b (start beat), d (beats, 0 = to the end), layer, alpha, fade_in, fade_out,
x, y, scale, ...type fields}`. Types: bg, video, effect, color, text, image.

The picture at any moment is computed only from the song time, so seek, pause and replay agree.

Limits: 200 events per level; one video at a time (top layer wins); video draws above backdrop
images; video must be OGV (Theora), max 250 MB, always muted; images are downscaled to 1600 px;
flash brightness is capped. Seeking inside a video needs Theora seek support in your Godot version;
without it, a playtest started mid-video shows it from the start. Imported media is deleted when the
last level using it is deleted (not when a single event is removed).
