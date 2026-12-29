#!/usr/bin/env bash
set -euo pipefail

project_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
out="$(realpath -m -- "${1:-$project_dir/dist/RayLiminal-linux-x86_64.tar.gz}")"
mkdir -p -- "$(dirname -- "$out")"
staging="$(mktemp -d)"
trap 'rm -rf -- "$staging"' EXIT

"${GODOT_BIN:-godot}" --headless --path "$project_dir" --export-release "Linux x86_64" "$staging/RayLiminal.x86_64"
cp -- "$project_dir/linux_bridge/70-rayliminal.rules" "$project_dir/assets/OFL-RayLiminalSansSC.txt" "$staging/"
# The tracking error message asks people to run this script.
cp -- "$project_dir"/linux_bridge/{setup-linux.sh,panel_host.py,desktop_window.py} "$staging/"
if [[ -n "${KWIN_EFFECT_BUILD:-}" ]]; then
    cp -- "$KWIN_EFFECT_BUILD/rayliminal-pointer.so" "$staging/"
    kwin_wayland --version 2>/dev/null | awk '/^kwin / { print $2 }' >"$staging/kwin-version.txt"
    test -s "$staging/kwin-version.txt"
fi
tar -czf "$out" -C "$staging" .
