Level data format (user://levels/<id>.json), version 1:
{ id, name, pack:"tiles", song:{file,orig_name,ext,title,artist,duration},
  bpm, offset (ms), notes:[{t: beat, k: lane 0..3, l: length in beats (0 = tap)}],
  diff 1..5, skin ("" = use setting), fav, created, edited, opened, best:{score,acc} }
Note time in seconds = offset/1000 + t * 60/bpm.
A future gameplay pack adds its own "pack" id, note schema and scene; Core
(App, Music, Store, Settings, SyncPanel) does not depend on the Tiles scripts.
