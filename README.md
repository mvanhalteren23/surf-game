# Surf MVP Greybox (Godot 4.3+)

Playable high-skill greybox built for **Mac + Pixel 10 Pro** (Android/Vulkan) with deterministic Daily Swell wave math, stylized HDR water shader, hybrid carving/pumping, barrel hazards, lip airs, live physics tuner HUD, 15Hz GZIP ghost replay (< 20 KB), Surf Crews social layer, and dynamic ElevenLabs-ready audio controller.

## 1. Run Immediately on Mac
1. Install **Godot 4.3+** (Standard edition).
2. Open Godot -> **Import** -> select `project.godot` inside this folder.
3. Press **Play (F5)** to ride immediately:
   - **W / S / A / D** (or drag left half of screen): Point the board — up/down the face, down the line, or back toward the curl for cutbacks. Pump rhythmically between the lower transition and steep upper wall to build speed.
   - Angle the board down the line on steep drops to avoid pearling.
   - **Space** (or hold right half): Stall into the hollow barrel. **R / F**: lean forward / back.
   - **J / L / I / K** (or swipe right half while airborne): 360 spin, Alley-Oop, Tail Grab, Indy Grab.
   - **TUNE** button (top-right): Adjust peel speed, wave height, pump boost, rail grip, stall drag, and air gravity live.

### Touch controls
- **PADDLE button** (bottom right, while paddling): tap for a stroke, hold to sprint. The ring shows arm stamina and it glows "HOLD = SPRINT!" when the tail starts lifting.
- **STAND UP button** (during the drop): the ring is a timing gauge. Tap when the white dot is in the green window ("NOW!") for a clean, critical pop-up.
- **DUCK DIVE button** pops up when chop is coming (or swipe down).
- Left thumb steers (a faint STEER stick shows where); right-side swipes still do tricks, and tapping/holding anywhere on the right still paddles.

### Start menu
- **First launch** drops you straight into a **guided wave** at Dawn Reef: one card at a time teaches paddle in → pop up → carve up and down the face → lean back to stall. Each step only ticks off when you actually do it, the heat clock waits until you finish, and **SKIP** ends it. It's saved, so it never shows again; replay it from **HOW TO RIDE → PLAY THE GUIDED WAVE**.
- The game opens on a title screen: your level and today's missions, **PICK A BREAK** (Dawn Reef, Emerald Point, Sunset Slab, with your PB on each), **PADDLE OUT**, **DAILY WAVE**, and **HOW TO RIDE**.
- Pause (**II**) → **MAIN MENU** returns to it (a daily try is finished and scored instead).

### Paddling in and standing up
- From the start of the paddle-in there are two buttons under your right thumb: **PADDLE** (tap to stroke, hold to sprint) and **STAND UP**.
- STAND UP stays dimmed while you paddle ("WAIT FOR THE WAVE", then "GET READY..."). Once the wave picks you up, it **flashes** during the best moment to pop up — hit it then for a perfect take-off.

### Two-thumb riding
- **Left thumb points the board.** Push where you want it to go on screen: down the line, up the face, or pull back toward the curl for a cutback. Full stick = sharp turn. The stick has a short 72 px throw and a response curve, so a light push already turns.
- **Right thumb is your weight.** Slide up to lean forward for speed; slide down to lean back to slow down and stall (that's how you let the lip pitch over you for a tube). Holding still is neutral. A quick flick up at the lip still launches an air, and swipes in the air are tricks. Keyboard: **R** / **F** lean forward / back, **Space** stalls.

### Carving, cutbacks & snaps
- The board has a real heading. Full stick turns it fast (about 4.6 rad/s at speed); a light touch holds a gentle angle; letting go trims back down the line.
- **Cutback**: pull the stick back toward the curl. Turning ~140° scores **POWER CUTBACK**; coming all the way round (~205°+) scores **ROUNDHOUSE CUTBACK**.
- **Vertical snap**: drive up the face, then whip it back down fast near the lip.
- **Bottom turn**: a hard turn out of the trough charges your next top turn or air.
- Sharp turns bleed some speed. Cranking a hard turn while slow (under ~7 m/s) bogs the rail and can catch it; at speed with weight on the tail, the fins release into a drift instead.

### The inside flats and the whitewash
- Carve off the bottom of the wave and keep going toward the beach: the **inside flats** are rideable water, but with no wave pushing you the board slows down — faster the further in you go. Turn back to the wave to keep the ride going, or glide to a stop: that ends the ride cleanly and scores it (no wipeout).
- Behind the curl the wave has broken into **whitewash**. If you fall behind the curl it drags you back and shoves you around ("WHITEWASH ON YOUR TAIL"); fall about 6 m behind on the lower face, in the trough or on the near flats and you get **WHITEWASHED**. Lean forward and run down the line to stay ahead of it. Far out on the flats it has lost its power.

### Getting barreled
- When the section starts to throw, the prompt says **TUBE FORMING** — lean back on the right thumb to stall and let the lip pitch over you.
- Inside, the camera sits **behind you, locked on the tube's centre line**, looking out the mouth. It doesn't chase you around the wall, and in the tube the stick uses fixed directions (up = up the wall toward the lip), so the controls never flip.
- **Tube balance**: the barrel keeps shoving you up toward the lip or down into the foam ball. A needle on the left shows it — keep it in the green with the left thumb (push opposite to the drift). It's an unstable balance that gets harder the longer you stay in (full difficulty ~3 s, and still climbing), the green band shrinks, and pinning the needle at the edge bucks you off (**LOST BALANCE**). Longer holds score more. The turbulence is seeded from the swell, so it's deterministic and ghost-safe.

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
