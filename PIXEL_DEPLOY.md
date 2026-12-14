# Dawn Patrol — Pixel-Only Deployment Guide (No Mac Required)

This project is pre-configured so you can run, edit, and install **Dawn Patrol** (`com.headabovedigital.dawnpatrol`) using **only your Pixel 10 Pro XL**—no MacBook Pro or ADB cable needed.

---

## Option 1: Fastest — Run & Export Directly on Your Pixel (Godot 4 Android Editor)

1. **Install Godot 4 for Android** on your Pixel from the Google Play Store or [godotengine.org/download](https://godotengine.org/download/).
2. **Download & Extract** `surf_mvp_godot4.zip` in the Pixel **Files** app into a folder such as `Documents/DawnPatrol`.
3. **Open in Godot 4 Android:**
   - Launch **Godot 4** -> tap **Import** -> select `Documents/DawnPatrol/project.godot`.
   - Wait a few seconds while Godot imports the 8 Mixamo `.fbx` animations and the 360° beach skybox.
4. **Play Immediately:** Tap the **Play** button (top-right) to run Dawn Patrol natively at 90–120Hz on Vulkan.
5. **Optional — Export a Standalone `.apk` Right on Your Pixel:**
   - Tap **Project -> Export** -> select the pre-configured **`Android (Pixel)`** preset (`arm64-v8a`, non-Gradle, signed debug).
   - Tap **Export Project...** -> save `DawnPatrol-arm64.apk` to `Downloads`.
   - Open `Downloads/DawnPatrol-arm64.apk` in the Files app to install it as a normal Android app icon on your home screen.
   - *(Note: Because `gradle_build/use_gradle_build=false` is already set, you do **not** need the separate GABE Gradle app for this build.)*

---

## Option 2: Automated 1-Tap Cloud `.apk` Builds (GitHub Actions on Your Pixel)

If you want standalone installable `.apk` files built automatically in the cloud whenever you edit code on your Pixel (or to share builds with friends):

1. Create a new repository on [GitHub](https://github.com/new) from Chrome on your Pixel and upload the unzipped project files (make sure `.github/workflows/build_pixel_apk.yml` and `export_presets.cfg` are included).
2. In your GitHub repo on your Pixel, open the **Actions** tab -> select **Build Dawn Patrol APK (Pixel)** -> tap **Run workflow**.
3. Wait ~2 minutes for the green checkmark.
4. Open your repo's **Releases** page -> tap **Dawn Patrol — Latest Pixel Build** -> tap **`DawnPatrol-arm64.apk`** to download and install directly onto your Pixel.
   - *(If your Pixel prompts for permission the first time, enable **Install unknown apps** for Chrome / Files.)*
