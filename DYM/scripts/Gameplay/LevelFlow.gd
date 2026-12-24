class_name LevelFlow
extends RefCounted
## Decides WHEN a run is over and HOW it ended (portable, unit-tested).
##
## The bug this replaces: the run finished only when `t > last_note_end + 1.5`, but the song clock
## stops at the song's duration. A level whose last note ended within 1.5 s of the end of the song
## could therefore never finish (empty screen, silent track). Now, once the audio has ended, game
## time keeps running on the wall clock for a short tail, so every note gets a verdict and the run
## always ends.

const SONG_TAIL := 1.2          # longest wait after the audio ended
const NONE := ""
const VICTORY := "victory"
const DEFEAT := "defeat"

var end_t := 0.0
var tail_us := 0
var tail_base := 0.0

func start(level_end: float) -> void:
    end_t = level_end
    resume()

## Call after a pause so that the paused time is not counted as tail time.
func resume() -> void:
    tail_us = 0
    tail_base = 0.0

## Game time: the song clock while audio plays, the wall clock after it ended.
func game_time(clock_t: float, audio_ended: bool, now_us: int) -> float:
    if not audio_ended:
        tail_us = 0
        return clock_t
    if tail_us == 0:
        tail_us = now_us
        tail_base = clock_t
    return tail_base + float(now_us - tail_us) / 1000000.0

## Returns "", "victory" or "defeat". Closes out the judge's open notes when the run is over.
func check(judge: Judge, t: float, audio_ended: bool) -> String:
    if judge.failed():
        return DEFEAT
    var done: bool = t > end_t
    if audio_ended and (not judge.unresolved() or t > tail_base + SONG_TAIL):
        done = true
    if not done:
        return NONE
    judge.close_out(tail_base if audio_ended else t)
    if judge.failed():
        return DEFEAT
    # reaching the end without hitting a single note is not a win
    if judge.fail_enabled and judge.total > 0 and judge.n_perf + judge.n_good == 0:
        return DEFEAT
    return VICTORY
