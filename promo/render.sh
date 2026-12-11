#!/bin/zsh
# Re-render Emberbit marketing visuals into promo/out/.
#   promo/render.sh            banner + video (picture + synthesized sound)
#   promo/render.sh banner     banner only
#   promo/render.sh video      video only (out/demo-silent.mp4 + out/demo.mp4)
#   promo/render.sh audio      re-synthesize the soundtrack and re-mux it onto out/demo-silent.mp4
#   promo/render.sh frames 3 9.5 16   preview PNGs (seconds) into $FRAMES_DIR (default: /tmp/emberbit-promo-frames)
set -euo pipefail
cd "$(dirname "$0")"
FFMPEG=${FFMPEG:-/opt/homebrew/bin/ffmpeg}
export FFMPEG
swift build -c release --product EmberbitPromo >/dev/null
BIN=.build/release/EmberbitPromo
TMP=$(mktemp -d /tmp/emberbit-promo.XXXXXX)
trap 'rm -rf -- "$TMP"' EXIT
mkdir -p out

render_video() { $BIN video out/demo-silent.mp4 60; }
render_audio() {
  $BIN audio "$TMP/raw.wav"
  python3 normalize_audio.py "$TMP/raw.wav" "$TMP/norm.wav" "$FFMPEG"
  "$FFMPEG" -hide_banner -loglevel error -y -i out/demo-silent.mp4 -i "$TMP/norm.wav" \
    -map 0:v -map 1:a -c:v copy -c:a aac -b:a 256k -ar 48000 -ac 2 -shortest -movflags +faststart out/demo.mp4
  echo "wrote out/demo.mp4 (video + AAC 256k stereo 48 kHz)"
}

case "${1:-all}" in
  banner) $BIN banner out/banner.png ;;
  video)  render_video; render_audio ;;
  audio)  render_audio ;;
  frames) shift; $BIN frames "${FRAMES_DIR:-/tmp/emberbit-promo-frames}" "$@" ;;
  all)    $BIN banner out/banner.png; render_video; render_audio ;;
  *) echo "usage: render.sh [all|banner|video|audio|frames <t...>]"; exit 2 ;;
esac
