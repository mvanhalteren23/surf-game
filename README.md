# Surf MVP Greybox (Godot 4.3+)

Playable high-skill greybox built for **Mac + Pixel 10 Pro** (Android/Vulkan) with deterministic Daily Swell wave math, stylized HDR water shader, hybrid carving/pumping, barrel hazards, lip airs, live physics tuner HUD, 15Hz GZIP ghost replay (< 20 KB), Surf Crews social layer, and dynamic ElevenLabs-ready audio controller.

## 1. Run Immediately on Mac
1. Install **Godot 4.3+** (Standard edition).
2. Open Godot -> **Import** -> select `project.godot` inside this folder.
3. Press **Play (F5)** to ride immediately:
   - **W / S / A / D** (or drag left half of screen): Point the board — up/down the face, down the line, or back toward the curl for cutbacks. Pump rhythmically between the lower transition and steep upper wall to build speed.
   - Angle the board down the line on steep drops to avoid pearling.
   - **Space** (or hold right half): Stall into the hollow barrel. **C** cycles the tube camera.
   - **J / L / I / K** (or swipe right half while airborne): 360 spin, Alley-Oop, Tail Grab, Indy Grab.
   - **TUNE** button (top-right): Adjust peel speed, wave height, pump boost, rail grip, stall drag, and air gravity live.

### Touch controls
- **PADDLE button** (bottom right, while paddling): tap for a stroke, hold to sprint. The ring shows arm stamina and it glows "HOLD = SPRINT!" when the tail starts lifting.
- **STAND UP button** (during the drop): the ring is a timing gauge. Tap when the white dot is in the green window ("NOW!") for a clean, critical pop-up.
- **DUCK DIVE button** pops up when chop is coming (or swipe down).
- Left thumb steers (a faint STEER stick shows where); right-side swipes still do tricks, and tapping/holding anywhere on the right still paddles.
- **Steering is screen-relative**: push the stick where you want the board to point *on screen* (it adapts to any camera, including the tube cams). The stick has a short 72 px throw and a response curve, so a light push already turns.

### Carving, cutbacks & snaps
- The board has a real heading. Full stick turns it fast (about 4.6 rad/s at speed); a light touch holds a gentle angle; letting go trims back down the line.
- **Cutback**: pull the stick back toward the curl. Turning ~140° scores **POWER CUTBACK**; coming all the way round (~205°+) scores **ROUNDHOUSE CUTBACK**.
- **Vertical snap**: drive up the face, then whip it back down fast near the lip.
- **Bottom turn**: a hard turn out of the trough charges your next top turn or air.
- Sharp turns bleed some speed. Cranking a hard turn while slow (under ~7 m/s) bogs the rail and can catch it; at speed with weight on the tail, the fins release into a drift instead.

### Getting barreled
- When the section starts to throw, the prompt says **TUBE FORMING** — hold the right side to stall and let the lip pitch over you.
- Inside, the **TUBE CAM** button (or **C** on keyboard) cycles: **FRONT** (deeper in the barrel looking back at you, the classic tube shot), **POV** (first person out the tube) and **CHASE** (the normal follow cam).
- Paddling is a procedural overhand crawl on the Mixamo rig (`SurferRig._pose_prone_procedural`): each tap plays one quick arm stroke, holding windmills both arms.

### Session loop
- **Daily Missions** — 3 new goals every UTC day (same for every player). Progress shows under the Special Meter; finish all 3 for **+1 retry token**.
- **XP & Levels** — every heat earns XP (score, heat total, PB bonus, missions). Titles go Grom → Local → Charger → Slab Hunter → Pro → Legend; every 5th level grants a retry token.
- **Personal Bests** — tracked per break. The HUD shows your PB and flips to **★ PB PACE** when you're ahead.
- **Results screen** — the heat now holds on the scorecard (XP bar, missions, PB delta) until you tap **SURF AGAIN**.
- **Pause** — the **II** button, any open menu, or backgrounding the phone freezes the heat clock so a daily try is never burned.

Progress is saved in `user://progression.json` (atomic writes, survives corrupt files).

## Tests
```bash
godot --headless --script tests/run_smoke_tests.gd
godot --headless --script tests/run_progression_tests.gd
godot --headless --script tests/run_controls_tests.gd
godot --headless --script tests/run_playtest_audit.gd
godot --headless --script tests/run_stress_audit.gd
```

## 2. Drop In ElevenLabs Pro Audio
`AudioController` (`scripts/audio/audio_controller.gd`) is pre-wired in `scenes/main_greybox.tscn` and silently skips missing files until you add audio. Drop `.ogg` (or `.wav`) files into `assets/audio/sfx/` and `assets/audio/voice/` following `assets/audio/README.md`.

## 3. One-Click USB Deploy to Pixel 10 Pro
1. On your Pixel 10 Pro: **Settings -> About phone -> tap Build number 7 times** -> **System -> Developer options -> enable USB debugging**.
2. On your Mac: install **Android Studio** (or `brew install --cask android-commandlinetools` + `brew install openjdk@17`).
3. In Godot: **Editor -> Editor Settings -> Export -> Android** -> set **Java SDK Path** and **Android SDK Path** (and generate a debug keystore via `keytool` if prompted).
4. In Godot: **Project -> Export -> Add -> Android** (download official export templates when prompted).
5. Plug your Pixel 10 Pro into your Mac via USB, accept the RSA prompt on the phone, and click the **Remote Deploy (Android icon)** in the top-right toolbar of Godot.
