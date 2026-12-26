#!/usr/bin/env bash
# Generates small test files in every format DYM probes/decodes (needs ffmpeg). Output: tools/tests/audio/
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$SCRIPT_DIR/tests/audio"
cd "$SCRIPT_DIR/tests/audio"
F="ffmpeg -hide_banner -loglevel error -y"
# 4 s source: 440->880 Hz sweep, a noise burst, a silent gap, a 2nd tone (stereo, slightly different per channel)
SRC="aevalsrc=exprs='0.5*sin(2*PI*(440+110*t)*t)+if(between(t,1.5,1.7),0.3*(random(0)-0.5),0)|0.4*sin(2*PI*660*t)*if(gt(t,2.5),1,0.3)*if(between(t,3.2,3.5),0,1)':s=44100:d=4"
$F -f lavfi -i "$SRC" -c:a pcm_s16le src16.wav
M="-metadata title=Test_Title -metadata artist=Test_Artist -metadata album=Test_Album"
# FLAC variants
$F -i src16.wav $M -c:a flac -compression_level 0 flac_16_st_44k_l0.flac
$F -i src16.wav $M -c:a flac -compression_level 5 flac_16_st_44k_l5.flac
$F -i src16.wav -c:a flac -compression_level 8 -frame_size 1152 flac_16_st_44k_l8_fs1152.flac
$F -i src16.wav -c:a flac -compression_level 12 -lpc_type cholesky flac_16_st_44k_l12.flac
$F -i src16.wav -ac 1 -ar 48000 -c:a flac flac_16_mono_48k.flac
$F -i src16.wav -ar 96000 -c:a flac -sample_fmt s32 -bits_per_raw_sample 24 flac_24_st_96k.flac
$F -i src16.wav -ar 22050 -c:a flac flac_16_st_22k.flac
$F -f lavfi -i "anoisesrc=d=2:c=white:r=44100:a=0.8" -ac 2 -c:a flac flac_noise.flac
$F -f lavfi -i "anullsrc=r=44100:cl=stereo" -t 2 -c:a flac flac_silence.flac
# WAV variants
$F -i src16.wav -c:a pcm_u8 wav_8.wav
cp src16.wav wav_16_st_44k.wav
$F -i src16.wav -ac 1 -ar 22050 -c:a pcm_s16le wav_16_mono_22k.wav
$F -i src16.wav -c:a pcm_s24le wav_24.wav
$F -i src16.wav -c:a pcm_s32le wav_32.wav
$F -i src16.wav -c:a pcm_f32le wav_f32.wav
$F -i src16.wav -c:a pcm_f64le wav_f64.wav
$F -i src16.wav -c:a adpcm_ms wav_adpcm_ms.wav
$F -i src16.wav -c:a pcm_alaw wav_alaw.wav
$F -i src16.wav $M -c:a pcm_s16le -write_id3v2 0 wav_tagged.wav
$F -i src16.wav -c:a pcm_s16le -f wav wave_ext.wave
# AIFF
$F -i src16.wav -c:a pcm_s16be aiff_16.aiff
$F -i src16.wav -c:a pcm_s24be aiff_24.aif
$F -i src16.wav -c:a pcm_s16le -f aiff aifc_sowt.aifc
# MP3 (CBR with ID3v2 + Xing, VBR, mono)
$F -i src16.wav $M -c:a libmp3lame -b:a 192k mp3_cbr192.mp3
$F -i src16.wav -c:a libmp3lame -q:a 2 mp3_vbr.mp3
$F -i src16.wav -ac 1 -ar 22050 -c:a libmp3lame -b:a 64k mp3_mono_22k.mp3
# Ogg Vorbis / Opus
$F -i src16.wav $M -c:a libvorbis -q:a 5 ogg_vorbis.ogg
$F -i src16.wav -ac 1 -c:a libvorbis -q:a 3 ogg_vorbis_mono.ogg
$F -i src16.wav $M -c:a libopus -b:a 128k ogg_opus.opus
$F -i src16.wav -c:a libopus -b:a 96k opus_in_ogg_ext.ogg
# AAC (ADTS), M4A AAC (moov at end / faststart), ALAC
$F -i src16.wav -c:a aac -b:a 128k aac_adts.aac
$F -i src16.wav $M -c:a aac -b:a 128k m4a_aac.m4a
$F -i src16.wav $M -c:a aac -b:a 128k -movflags +faststart m4a_aac_faststart.m4a
$F -i src16.wav -ac 1 -ar 48000 -c:a aac -b:a 64k m4a_aac_mono_48k.m4a
$F -i src16.wav $M -c:a alac m4a_alac.m4a
# Wrong extension / corrupted / truncated
cp mp3_cbr192.mp3 mp3_named_wav.wav
cp flac_16_st_44k_l5.flac flac_named_mp3.mp3
cp m4a_aac.m4a aac_named_ogg.ogg
head -c 20000 flac_16_st_44k_l5.flac > flac_truncated.flac
head -c 3000 ogg_vorbis.ogg > ogg_truncated.ogg
python3 - << 'PY'
import random
b = bytearray(open("flac_16_st_44k_l5.flac","rb").read())
random.seed(3)
for _ in range(40):
    i = random.randrange(len(b)//2, len(b)-100); b[i] ^= 0xFF
open("flac_corrupt.flac","wb").write(b)
open("garbage.mp3","wb").write(bytes(random.randrange(256) for _ in range(5000)))
open("empty.wav","wb").write(b"")
open("text_named.flac","wb").write(b"this is not audio at all, just text" * 20)
PY
rm -f src16.wav.tmp
ls -1 | wc -l
