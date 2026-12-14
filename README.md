# Surf MVP Greybox (Godot 4.3+)

Playable high-skill greybox built for **Mac + Pixel 10 Pro** (Android/Vulkan) with deterministic Daily Swell wave math, stylized HDR water shader, hybrid carving/pumping, barrel hazards, lip airs, live physics tuner HUD, 15Hz GZIP ghost replay (< 20 KB), Surf Crews social layer, and dynamic ElevenLabs-ready audio controller.

## 1. Run Immediately on Mac
1. Install **Godot 4.3+** (Standard edition).
2. Open Godot -> **Import** -> select `project.godot` inside this folder.
3. Press **Play (F5)** to ride immediately:
   - **W / S** (or drag left half of screen): Carve up/down the wave face. Pump rhythmically between the lower transition and steep upper wall to build speed.
   - **A / D**: Trim back/forward (angle forward on steep drops to avoid pearling).
   - **Space** (or hold right half): Stall into the hollow barrel.
   - **J / L / I / K** (or swipe right half while airborne): 360 spin, Alley-Oop, Tail Grab, Indy Grab.
   - **TUNE** button (top-right): Adjust peel speed, wave height, pump boost, rail grip, stall drag, and air gravity live.

## 2. Drop In ElevenLabs Pro Audio
`AudioController` (`scripts/audio/audio_controller.gd`) is pre-wired in `scenes/main_greybox.tscn` and silently skips missing files until you add audio. Drop `.ogg` (or `.wav`) files into `assets/audio/sfx/` and `assets/audio/voice/` following `assets/audio/README.md`.

## 3. One-Click USB Deploy to Pixel 10 Pro
1. On your Pixel 10 Pro: **Settings -> About phone -> tap Build number 7 times** -> **System -> Developer options -> enable USB debugging**.
2. On your Mac: install **Android Studio** (or `brew install --cask android-commandlinetools` + `brew install openjdk@17`).
3. In Godot: **Editor -> Editor Settings -> Export -> Android** -> set **Java SDK Path** and **Android SDK Path** (and generate a debug keystore via `keytool` if prompted).
4. In Godot: **Project -> Export -> Add -> Android** (download official export templates when prompted).
5. Plug your Pixel 10 Pro into your Mac via USB, accept the RSA prompt on the phone, and click the **Remote Deploy (Android icon)** in the top-right toolbar of Godot.
