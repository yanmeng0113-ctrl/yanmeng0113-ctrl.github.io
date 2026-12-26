#!/bin/bash
# Verify + render pipeline for the Astra 3D trial project.
# Usage: ./render.sh [seconds]   (default 36s tour at 30fps)
set -u
GODOT=~/workspace/tools/godot/Godot_v4.7.2-stable_linux.x86_64
PROJ="$(cd "$(dirname "$0")" && pwd)"
SECS=${1:-36}
FRAMES=$((SECS * 30))

echo "== import =="
"$GODOT" --headless --path "$PROJ" --import 2>&1 | tail -3

echo "== headless scene check =="
"$GODOT" --headless --path "$PROJ" --script ~/workspace/custom-skills/godot-3d-essentials/assets/check_3d_scene.gd -- res://main.tscn
echo "check exit: $?"

echo "== movie render (${SECS}s, ${FRAMES} frames) =="
rm -f "$PROJ/shots"/f*.png
xvfb-run -a "$GODOT" --path "$PROJ" --rendering-driver opengl3 \
  --fixed-fps 30 --write-movie "$PROJ/shots/f.png" --quit-after "$FRAMES" res://main.tscn 2>&1 | tail -5
ls "$PROJ/shots" | head -3
ls "$PROJ/shots" | wc -l
