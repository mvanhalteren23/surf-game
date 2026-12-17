#!/usr/bin/env bash
# One-time setup for an agent session: Godot 4.7.2 (headless + render), Xvfb and Mesa Vulkan so
# screenshots can be rendered without a GPU. Safe to re-run.
set -euo pipefail
GODOT_VERSION="4.7.2-stable"
DEST="${GODOT_HOME:-$HOME/.local/godot}"
if ! command -v godot >/dev/null 2>&1; then
  mkdir -p "$DEST"
  url="https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}/Godot_v${GODOT_VERSION}_linux.x86_64.zip"
  echo "Downloading $url"
  curl -fsSL "$url" -o "$DEST/godot.zip"
  (cd "$DEST" && unzip -oq godot.zip && rm godot.zip)
  ln -sf "$DEST/Godot_v${GODOT_VERSION}_linux.x86_64" /usr/local/bin/godot 2>/dev/null \
    || { mkdir -p "$HOME/.local/bin"; ln -sf "$DEST/Godot_v${GODOT_VERSION}_linux.x86_64" "$HOME/.local/bin/godot"; echo "Add ~/.local/bin to PATH"; }
fi
# Without Mesa's software Vulkan driver (lavapipe) "--rendering-driver vulkan" silently falls back to
# OpenGL, so the "vulkan" screenshots would really be Compatibility-renderer shots.
if ! command -v xvfb-run >/dev/null 2>&1 || ! ls /usr/share/vulkan/icd.d/lvp_icd*.json >/dev/null 2>&1; then
  (sudo -n true 2>/dev/null && SUDO=sudo) || SUDO=""
  $SUDO apt-get update -qq
  DEBIAN_FRONTEND=noninteractive $SUDO apt-get install -y -qq xvfb mesa-vulkan-drivers libgl1 >/dev/null
fi
godot --version
cd "$(dirname "$0")/.." && godot --headless --import >/dev/null 2>&1 || true
echo "Agent setup OK"
