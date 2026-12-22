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
- The game opens on a title screen: your level and today's missions, **PICK A BREAK** (Dawn Reef, Emerald Point, Sunset Slab, with your PB on each), **PADDLE OUT**, **DAILY WAVE**, and **HOW TO RIDE**.
- Pause (**II**) → **MAIN MENU** returns to it (a daily try is finished and scored instead).

### Paddling in and standing up
- From the start of the paddle-in there are two buttons under your right thumb: **PADDLE** (tap to stroke, hold to sprint) and **STAND UP**.
- STAND UP works any time. Press it early with a wave rolling in and you take off right away (a slower, early entry); press it with no wave near and you hop up on flat water and lose your paddle speed. Once the wave picks you up it **flashes** during the best moment to pop up — hit it then for a perfect take-off.

### Two-thumb riding
- **Left thumb points the board.** Push where you want it to go on screen: down the line, up the face, or pull back toward the curl for a cutback. Full stick = sharp turn. The stick has a short 72 px throw and a response curve, so a light push already turns.
- **Right thumb is your weight.** Touch anywhere on the right ~half of the screen (it starts a little left of centre) and slide up to lean forward for speed, down to lean back to slow down and stall. The stick is **sticky**: it follows your thumb if you slide past full travel, so reversing is instant, and once grabbed it never lets go until you lift — even if your thumb wanders over a button or the other half. Holding still is neutral. A quick flick up at the lip still launches an air, and swipes in the air are tricks. Keyboard: **R** / **F** lean forward / back, **Space** stalls.

### Carving, cutbacks & snaps
- The board has a real heading. Full stick turns it fast (about 4.6 rad/s at speed); a light touch holds a gentle angle; letting go trims back down the line.
- **Cutback**: pull the stick back toward the curl. Turning ~140° scores **POWER CUTBACK**; coming all the way round (~205°+) scores **ROUNDHOUSE CUTBACK**.
- **Airs**: hands-off, the board is aimed to come down mid-face. Up/down on the stick moves the landing spot; the stick only spins the board after you've let it centre once. Let go on the way down and it levels out. Still crooked past 38° or down in the trough = wipeout.
- **Too slow at the lip**: you slide back down the face instead of wiping out (unless you're right under the curl). Pick up speed, then launch.
- **Obstacles**: only other surfers, boogie boarders and channel buoys, well spaced, and nothing can hit you inside the barrel.
- **Vertical snap**: drive up the face, then whip it back down fast near the lip.
- **Bottom turn**: a hard turn out of the trough charges your next top turn or air.
- Sharp turns bleed some speed. Cranking a hard turn while slow (under ~7 m/s) bogs the rail and can catch it; at speed with weight on the tail, the fins release into a drift instead.

### The inside flats and the whitewash
- Carve off the bottom of the wave and keep going toward the beach: the **inside flats** are rideable water, but with no wave pushing you the board slows down — faster the further in you go. Turn back to the wave to keep the ride going, or glide to a stop: that ends the ride cleanly and scores it (no wipeout).
- Behind the curl the wave has broken into **whitewash**. If you fall behind the curl it drags you back and shoves you around ("WHITEWASH ON YOUR TAIL"); fall about 6 m behind on the lower face, in the trough or on the near flats and you get **WHITEWASHED**. Lean forward and run down the line to stay ahead of it. Far out on the flats it has lost its power.

### Getting barreled
- **The power zone is ahead of the curl.** The best riding area (most drive, the POWER POCKET flow bonus, best launch speed for airs) sits on the steep face about 11–15 m ahead of the curl, depending on the break. That's where you carve, snap and fly; you don't have to hug the curl.
- **The tube is earned.** You only get in within a few metres of the curl, and only when you're set up:
  - **Positioning**: mid-face (not low in the trough, not up under the lip).
  - **Timing**: slowed down enough to let the curl reach you (lean back on the right thumb to stall).
  - **Balance**: trimming straight down the line with the board settled, not mid-turn.
  If something's off the prompt tells you what ("TOO FAST", "TOO HIGH", "SQUARE UP"…). A sloppy entry starts the balance needle off-centre. Get caught high under the falling lip without the set-up and it takes you out (**CAUGHT INSIDE**).
- Once inside, lean forward to hold your depth — stay stalled and the curl swallows you from behind (**CLAMPED SHUT**). Only an exit out the front counts as a clean tube.
- When the section starts to throw, the prompt says **TUBE FORMING**.
- **Slow motion**: time eases down to about half speed in the air and 60% in the barrel, then back to normal, so you have more real time to steer, swipe and balance.
- Inside, the camera sits **behind you, locked on the tube's centre line**, looking out the mouth. It doesn't chase you around the wall, and in the tube the stick uses fixed directions (up = up the wall toward the lip), so the controls never flip.
- **Tube balance**: the barrel keeps shoving you up toward the lip or down into the foam ball. A big bar along the bottom of the screen shows it (FOAM on the left, LIP on the right — the wall is on your right in the tube view). Push the left stick the opposite way (left/right, or down/up) to keep the needle in the green; a PUSH arrow shows which way. It gets harder the longer you stay in (full difficulty ~3 s, and still climbing) and the green band shrinks; pin the needle at an end for about a third of a second and you're bucked off (**LOST BALANCE**). Longer holds score more. The turbulence is seeded from the swell, so it's deterministic and ghost-safe.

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
