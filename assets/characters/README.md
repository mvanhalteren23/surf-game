# Dawn Patrol — Mixamo / Blender Surfer Drop-In Guide

You do **not** need Blender to test a Mixamo surfer in Godot 4.3+ — Godot imports `.fbx` directly.

## 60-Second Mixamo Setup
1. Go to [mixamo.com](https://www.mixamo.com) (free Adobe account).
2. Click **Characters** and pick an athletic/beach character (e.g., **Remy**, **Megan**, **Bryce**, or **Y Bot / X Bot** for greybox testing).
3. Click **Animations**, search **Surf** or **Skateboarding** (or **Swimming** for paddling), and click **Download**:
   - **Format**: `FBX Binary (.fbx)`
   - **Skin**: `With Skin`
   - **Frames per Second**: `30`
   - **Keyframe Reduction**: `None`
4. Rename the downloaded file to **`surfer.fbx`** (or export as **`surfer.glb`** from Blender) and drop it into:
   ```text
   surf-mvp/assets/characters/surfer.fbx
   ```
5. Open the project in Godot 4 (it will auto-import `surfer.fbx`) and hit **Remote Deploy** to your Pixel.

## What `SurferController` Handles Automatically
- Auto-detects `res://assets/characters/surfer.glb` or `res://assets/characters/surfer.fbx`.
- Detects Mixamo rigs (`mixamorig` bones) and automatically corrects Mixamo's `+Z` forward facing to Godot's `-Z` forward facing.
- Hides the procedural greybox rig and drives your Mixamo surfer with CoM crouch, rail lean, prone paddle pitch, and ankle-leash wipeouts.
- Plays `mixamo_com` (default single-clip Mixamo export) or named clips (`Paddle_Loop`, `DuckDive`, `PopUp`, `Idle_Stance`) if bundled.
