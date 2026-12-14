# Audio Drop-In Guide (ElevenLabs Pro -> Godot 4.3+)

`AudioController` (`res://scripts/audio/audio_controller.gd`) auto-loads `.ogg` (or `.wav`) files from `sfx/` and `voice/` on boot and safely skips any missing files so the greybox runs silently with zero errors until you drop assets in.

## 1. Continuous Loops (`res://assets/audio/sfx/`)
Enable **Loop** in Godot's Import dock (or let `AudioController` enable `.ogg` looping at runtime):
- `ocean_bed.ogg` — Ambient rolling ocean swell & whitewater wash
- `carve_spray.ogg` — High-pressure surfboard rail spray & water hiss
- `barrel_roar.ogg` — Deep hollow barreling wave cavern roar (crossfaded by `barrel_depth`)
- `air_wind.ogg` — Clean rushing coastal wind while airborne

## 2. One-Shot SFX (`res://assets/audio/sfx/`)
- `lip_launch.ogg` — Punchy lip-kick water snap on air launch
- `land_clean.ogg` — Crisp board slap & spray on clean landing
- `land_sketchy.ogg` — Heavy flat splash on sketchy landing
- `lip_snap.ogg` — Aggressive tail-blow fin release spray
- `barrel_spit.ogg` — Pressurized air-and-foam blast exiting the tube
- `wipeout_heavy.ogg` — Heavy underwater tumble & whitewater crash

## 3. Surf Announcer Lines (`res://assets/audio/voice/`)
Drop 1–3 numbered variants (`_01.ogg`, `_02.ogg`, `_03.ogg`) per category:
- Wipeout Roasts:
  - `roast_pearl_01.ogg` .. `03.ogg` (`PEARLED_NOSEDIVE`)
  - `roast_lip_clip_01.ogg` .. `03.ogg` (`LIP_CLIP`)
  - `roast_foam_ball_01.ogg` .. `03.ogg` (`FOAM_BALL`)
  - `roast_flat_landing_01.ogg` .. `03.ogg` (`FLAT_TROUGH_LANDING`)
  - `roast_crooked_01.ogg` .. `03.ogg` (`CROOKED_LANDING`)
  - `roast_closed_out_01.ogg` .. `03.ogg` (`CLOSED_OUT`)
  - `roast_generic_01.ogg` .. `03.ogg` (fallback)
- Hype Callouts:
  - `hype_barrel_01.ogg` .. `03.ogg` (`BARREL_EXIT`)
  - `hype_air_01.ogg` .. `03.ogg` (clean big airs)
  - `hype_snap_01.ogg` .. `02.ogg` (`LIP_SNAP`)

## Optional Audio Buses
In Godot's **Audio** bottom panel, you can add `SFX` and `Voice` buses (both routed to `Master`). `AudioController` automatically routes to them when present and falls back to `Master` otherwise.
