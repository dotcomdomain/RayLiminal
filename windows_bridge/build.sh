#!/usr/bin/env bash
set -euo pipefail

project_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
out="${1:-$project_dir/dist/windows}"
mkdir -p -- "$out"
out="$(realpath -- "$out")"
"${MINGW_CXX:-x86_64-w64-mingw32-g++}" -std=c++17 -O2 -Wall -Wextra -Werror \
    -mwindows -static -s "$project_dir/windows_bridge/rayneo_hid.cpp" \
    -lsetupapi -lhid -lws2_32 -o "$out/rayliminal-tracking.exe"
"${GODOT_BIN:-godot}" --headless --path "$project_dir" --export-release "Windows x86_64" "$out/RayLiminal.exe"
