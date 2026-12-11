#!/usr/bin/env python3
"""Two-pass EBU R128 normalization: soft peak limiter, then linear loudnorm to -16 LUFS / -1.5 dBTP.
usage: normalize_audio.py <in.wav> <out.wav> [ffmpeg]"""
import json, subprocess, sys

src, dst = sys.argv[1], sys.argv[2]
ff = sys.argv[3] if len(sys.argv) > 3 else "/opt/homebrew/bin/ffmpeg"
TARGET = dict(I=-16.0, TP=-1.5, LRA=14.0)

def measure(chain):
    r = subprocess.run([ff, "-hide_banner", "-nostats", "-i", src, "-af",
                        chain + f",loudnorm=I={TARGET['I']}:TP={TARGET['TP']}:LRA={TARGET['LRA']}:print_format=json",
                        "-f", "null", "-"], capture_output=True, text=True, check=True)
    err = r.stderr
    return json.loads(err[err.rindex("{"):err.rindex("}") + 1])

# Pre-gain toward the target, then a gentle look-ahead limiter catches the few transients.
m0 = measure("anull")
pre = TARGET["I"] - float(m0["input_i"])
pre_chain = f"volume={pre:.2f}dB,alimiter=limit=0.70:attack=4:release=80:level=false:asc=1"
m = measure(pre_chain)
final = (pre_chain + f",loudnorm=I={TARGET['I']}:TP={TARGET['TP']}:LRA={TARGET['LRA']}"
         f":measured_I={m['input_i']}:measured_TP={m['input_tp']}:measured_LRA={m['input_lra']}"
         f":measured_thresh={m['input_thresh']}:offset={m['target_offset']}:linear=true,aresample=48000")
subprocess.run([ff, "-hide_banner", "-loglevel", "error", "-y", "-i", src, "-af", final,
                "-ar", "48000", "-c:a", "pcm_f32le", dst], check=True)
print(f"normalized {src} -> {dst}: raw {m0['input_i']} LUFS, pre-gain {pre:+.1f} dB, "
      f"limited {m['input_i']} LUFS / {m['input_tp']} dBTP, offset {m['target_offset']}")
