#!/usr/bin/env bash
set -euo pipefail

project_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
out="$(realpath -m -- "${1:-$project_dir/dist/RayLiminal-linux-x86_64.tar.gz}")"
mkdir -p -- "$(dirname -- "$out")"
staging="$(mktemp -d)"
trap 'rm -rf -- "$staging"' EXIT

"${GODOT_BIN:-godot}" --headless --path "$project_dir" --export-release "Linux x86_64" "$staging/RayLiminal.x86_64"
cp -- "$project_dir"/linux_bridge/{setup-linux.sh,panel_host.py,70-rayliminal.rules} "$project_dir/assets/OFL-RayLiminalSansSC.txt" "$staging/"
tar -czf "$out" -C "$staging" RayLiminal.x86_64 setup-linux.sh panel_host.py 70-rayliminal.rules OFL-RayLiminalSansSC.txt
