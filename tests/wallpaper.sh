#!/bin/bash
set -euo pipefail
python3 - <<'PY'
import plistlib
from pathlib import Path
v = next(x.split(':',1)[1].strip() for x in Path('control').read_text().splitlines() if x.startswith('Version:'))
meta = plistlib.loads(Path('resources/bundle/Info.plist').read_bytes())
assert v == meta['CFBundleShortVersionString'] == meta['CFBundleVersion']
PY
app=build/Wallpaper.app
id=com.iosvn.testing.wallpaper
mkdir -p "$app"
device="$(xcrun simctl list -j devices available | python3 -c 'import json,sys; print(next(d["udid"] for k,v in sorted(json.load(sys.stdin)["devices"].items(),reverse=True) if "iOS" in k and int(k.split("iOS-")[-1].split("-")[0])>=26 for d in v if "iPhone" in d["name"]))')"
echo "Testing $device on $(xcrun --sdk iphonesimulator --show-sdk-version)"
xcrun simctl boot "$device"
# Build the fixture in parallel with installation of the media generator.
python3 -m venv build/env
build/env/bin/pip -q install --disable-pip-version-check imageio-ffmpeg==0.6.0 &
install=$!
trap 'xcrun simctl shutdown "$device" || true' EXIT
python3 - <<'PY'
import plistlib
with open('build/Wallpaper.app/Info.plist','wb') as f:
    plistlib.dump(dict(CFBundleIdentifier='com.iosvn.testing.wallpaper',CFBundleName='Wallpaper',CFBundleExecutable='Wallpaper',CFBundlePackageType='APPL',CFBundleVersion='1',CFBundleShortVersionString='1.0',MinimumOSVersion='15.1',UILaunchScreen={}),f)
PY
xcrun --sdk iphonesimulator clang -isysroot "$(xcrun --sdk iphonesimulator --show-sdk-path)" -target "$(uname -m)-apple-ios15.1-simulator" -fobjc-arc -Wno-deprecated-declarations -Isrc/Core -Isrc/Features/AppChrome tests/wallpaper.m src/Core/FBPV.m src/Core/FBPPrefs.m src/Features/AppChrome/{FBPWallpaper,FBPSurfaces,FBPButtonGlass,FBPSettingsGlass,FBPWallpaperController}.m -framework ImageIO -framework PhotosUI -framework CoreGraphics -framework QuartzCore -framework UniformTypeIdentifiers -framework AVKit -framework UIKit -framework Foundation -framework AVFoundation -framework Photos -framework CoreMedia -o "$app/Wallpaper"
wait "$install"
ff="$(build/env/bin/python -c 'import imageio_ffmpeg;print(imageio_ffmpeg.get_ffmpeg_exe())')"
"$ff" -loglevel error -f lavfi -i testsrc2=size=320x640:rate=24 -f lavfi -i sine=frequency=440 -t 2 -c:v libx264 -c:a aac -y "$app/test.mp4"
"$ff" -loglevel error -i "$app/test.mp4" -frames:v 1 -y "$app/test.png"
codesign --force --sign - --timestamp=none "$app"
xcrun simctl bootstatus "$device" -b
xcrun simctl install "$device" "$app"
dir="$(xcrun simctl get_app_container "$device" "$id" data)"
xcrun simctl launch --stderr="$PWD/build/check.log" "$device" "$id"
for _ in {1..75}; do
  if [[ -s "$dir/Documents/result" ]]; then break; fi
  sleep .5
done
grep "Simulator runtime" build/check.log || true
cat "$dir/Documents/result" || true
echo
if ! grep -q '^PASS' "$dir/Documents/result"; then tail -40 build/check.log; exit 1; fi
