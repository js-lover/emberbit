# Emberbit promo

Marketing visuals for the README and release posts, rendered from code.

| File | What |
|---|---|
| `out/banner.png` | README banner, 2560×960 (1280×480 @2x) |
| `out/demo.mp4` | 23 s demo, 1920×1080, 60 fps, H.264 (yuv420p, CRF 16, faststart) + AAC 256k stereo 48 kHz sound design, -16 LUFS |
| `out/demo-silent.mp4` | the same picture without audio |

## Re-render

```bash
promo/render.sh            # banner + video (about 1 minute on Apple Silicon)
promo/render.sh banner
promo/render.sh video     # picture + sound
promo/render.sh audio     # re-synthesize sound and re-mux onto demo-silent.mp4
promo/render.sh frames 3 9.5 16    # preview PNGs at those seconds
```

Needs Xcode / Swift 5.10+, `python3` (stdlib only) and `ffmpeg` (default `/opt/homebrew/bin/ffmpeg`, override with `FFMPEG=`).

## How it works

`promo/` is a standalone Swift package (`EmberbitPromo`). It renders every frame with SwiftUI
`ImageRenderer` at 2x and pipes raw BGRA frames to `ffmpeg`. Each frame is a pure function of
time `t`, so the output is deterministic.

- `Sources/EmberbitPromo/App/` are **symlinks** to the app's `Mascot.swift`, `ClaudeSpinner.swift`
  and `AgentEvents.swift`. The pixel mascot (`MascotRenderer.draw`), the ember spark and the agent
  titles and tints always match the shipping app. The mascot is drawn at 1 px per art pixel and
  scaled nearest-neighbor, so it stays crisp.
- `Shims.swift` copies `Palette`, `NotchShape`, `TextMetrics` and the `animationsPaused`
  environment key from the app. Keep it in sync if those change.
- `Components.swift` contains frame-driven copies of the island views (compact view, top bar,
  session tabs, header, plan, diff and permission card, summary, quick reply), with the same
  sizes and fonts as `IslandView.swift`.
- `Video.swift` holds the storyboard, captions and cursor path. `Banner.swift` holds the banner layout.
  Menu-bar items fade, blur and slide away whenever the island grows past its compact width
  (`Story.menuHide`), and only items that stay at least 24 pt clear of the compact island are shown.
- `Audio.swift` holds the sound design. Every sound is synthesized (oscillators, filtered noise and a
  Freeverb-style reverb); there are no samples and no system sounds. Cue times are read from the same
  `Story` / `Script` / `CursorPath` constants as the picture, so audio stays in sync when the
  timeline changes. `normalize_audio.py` runs a gentle limiter, then a two-pass linear `loudnorm`
  to -16 LUFS integrated and -1.5 dBTP.

Storyboard (seconds): 0–3.5 the island grows out of the notch and expands · 3.6–7.3 live progress ·
7.4–11.3 approve a diff from the notch · 11.4–15 multiple agents · 15–19 copy the summary and reply ·
19–23 closing with the `brew install` command.
