#!/usr/bin/env bash
set -euo pipefail

project_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
: "${ANDROID_SDK_ROOT:?Set ANDROID_SDK_ROOT to your Android SDK directory}"
: "${JAVA_HOME:?Set JAVA_HOME to your JDK 17 directory}"
godot="${GODOT_BIN:-godot}"
tools="${ANDROID_BUILD_TOOLS:-$ANDROID_SDK_ROOT/build-tools/35.0.0}"
android_jar="${ANDROID_JAR:-$ANDROID_SDK_ROOT/platforms/android-35/android.jar}"
keystore="${ANDROID_DEBUG_KEYSTORE:-$HOME/.android/debug.keystore}"
out="${1:-$project_dir/dist/RayLiminal.apk}"
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
mkdir -p -- "$work/classes" "$work/dex" "$(dirname -- "$out")"

# Godot's template contains the runtime. The Java bridge needs no new manifest
# entries and is discovered through JavaClassWrapper when the app starts.
"$JAVA_HOME/bin/javac" --release 8 -cp "$android_jar" -d "$work/classes" "$project_dir/android_bridge/src/DisplayBridge.java"
"$JAVA_HOME/bin/jar" cf "$work/bridge.jar" -C "$work/classes" .
"$tools/d8" --lib "$android_jar" --min-api 24 --output "$work/dex" "$work/bridge.jar"
"$godot" --headless --path "$project_dir" --export-debug Android "$work/template.apk"

python3 - "$work/template.apk" "$work/dex/classes.dex" "$work/unsigned.apk" <<'PY'
import re
import sys
from zipfile import ZIP_DEFLATED, ZipFile

template, dex, output = sys.argv[1:]
with ZipFile(template) as source, ZipFile(output, 'w') as target:
    entries = source.infolist()
    dex_numbers = [
        int(match.group(1) or 1)
        for entry in entries
        if (match := re.fullmatch(r'classes(\d*)\.dex', entry.filename))
    ]
    for entry in entries:
        if re.fullmatch(r'META-INF/[^/]+\.(SF|RSA|DSA|EC|MF)', entry.filename, re.I):
            continue
        target.writestr(entry, source.read(entry))
    target.write(dex, f'classes{max(dex_numbers) + 1}.dex', ZIP_DEFLATED)
PY

"$tools/zipalign" -P 16 -f 4 "$work/unsigned.apk" "$work/aligned.apk"
"$tools/apksigner" sign --ks "$keystore" --ks-key-alias androiddebugkey \
    --ks-pass pass:android --v4-signing-enabled false --out "$work/signed.apk" "$work/aligned.apk"
"$tools/zipalign" -c -P 16 4 "$work/signed.apk"
"$tools/apksigner" verify "$work/signed.apk"
cp -- "$work/signed.apk" "$out"
