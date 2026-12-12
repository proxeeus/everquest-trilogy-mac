#!/bin/bash
# Put the built client into "EverQuest Trilogy.app" (it plays the client copy in decomp/client, with "patchme")
D="$(cd "$(dirname "$0")/.." && pwd)"; A="$D/EverQuest Trilogy.app"; C="$A/Contents"
mkdir -p "$C/MacOS" "$C/Resources"; rm -f "$C/MacOS/eqgame"; cp "$D/build/eqgame" "$C/MacOS/eqgame"   # a new file: a client that is running keeps the old one
printf '%s\n' "$D/run" > "$C/Resources/daisy-root"
# the game's own icon, read from your copy of it
[ "$C/Resources/icon.icns" -nt "$D/client/eqgame.exe" ] || "$D/venv/bin/python" "$D/scripts/icon.py" "$D/client/eqgame.exe" "$C/Resources/icon.icns" || rm -f "$C/Resources/icon.icns"
cat > "$C/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>EverQuest Trilogy</string><key>CFBundleDisplayName</key><string>EverQuest Trilogy</string>
<key>CFBundleIdentifier</key><string>local.eqtrilogy.client</string><key>CFBundleExecutable</key><string>eqgame</string>
<key>CFBundleIconFile</key><string>icon</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleVersion</key><string>1</string><key>CFBundleShortVersionString</key><string>0.1</string>
<key>LSMinimumSystemVersion</key><string>13.0</string><key>NSHighResolutionCapable</key><true/>
<key>LSEnvironment</key><dict><key>W64_ARGS</key><string>patchme</string><key>PE2_WINDOWED</key><string>1</string></dict>
</dict></plist>
PL
codesign -s - -f "$A" 2>&1 | tail -1; touch "$A"   # Finder looks again
