#!/usr/bin/env bash
# All checks that run without Godot (needs python3 + ffmpeg).
cd "$(dirname "$0")"
[ -f audio/flac_16_st_44k_l5.flac ] && [ -f audio/wav_f64.wav ] || bash ../gen_test_audio.sh >/dev/null
rc=0
for t in test_clock.py test_judge.py test_flow.py test_flac.py test_wav.py test_probe.py test_latency.py test_route.py test_visual.py test_layers.py test_colors.py test_media.py test_containers.py ../check_i18n.py; do
    out=$(python3 "$t" 2>&1); code=$?
    printf '%-22s %s  (%s PASS lines, %s FAIL)\n' "$(basename "$t")" "$([ $code -eq 0 ] && echo OK || echo FAILED)" "$(grep -c '^PASS' <<<"$out")" "$(grep -c '^FAIL' <<<"$out")"
    [ $code -ne 0 ] && { echo "$out" | grep -v '^PASS' | tail -15; rc=1; }
done
(cd ../.. && python3 tools/xref_check.py) || rc=1
exit $rc
