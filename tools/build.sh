#!/bin/sh
# Builds ScallopAV.app from the sources in app/.
# Usage: tools/build.sh [OUTPUT_FOLDER]      (default: build/ in the project folder)
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:-$ROOT/build}"
APP="$OUT/ScallopAV.app"
PLIST="$APP/Contents/Info.plist"
mkdir -p "$OUT"
rm -rf "$APP"
osacompile -s -o "$APP" "$ROOT/app/ScallopAV.applescript"
cp "$ROOT"/app/*.pl "$ROOT"/app/*.pm "$ROOT/app/resources/Artwork.png" "$APP/Contents/Resources/"
# Name the running program ScallopAV too, instead of the generic "applet".
mv "$APP/Contents/MacOS/applet" "$APP/Contents/MacOS/ScallopAV"
mv "$APP/Contents/Resources/applet.rsrc" "$APP/Contents/Resources/ScallopAV.rsrc"
plutil -replace CFBundleExecutable -string ScallopAV "$PLIST"
plutil -replace CFBundleName -string ScallopAV "$PLIST"
plutil -replace CFBundleDisplayName -string ScallopAV "$PLIST"
plutil -replace CFBundleIdentifier -string local.scallopav "$PLIST"
# Use the clam icon. Assets.car and CFBundleIconName would otherwise take priority.
cp "$ROOT/app/resources/ScallopAV.icns" "$ROOT/LICENSE" "$APP/Contents/Resources/"
rm -f "$APP/Contents/Resources/applet.icns" "$APP/Contents/Resources/Assets.car"
plutil -replace CFBundleIconFile -string ScallopAV "$PLIST"
plutil -remove CFBundleIconName "$PLIST"
# Drop osacompile's default permission messages: ScallopAV does not use these services.
for key in $(plutil -convert xml1 -o - "$PLIST" | sed -n 's:.*<key>\(NS[A-Za-z]*UsageDescription\)</key>.*:\1:p'); do
  plutil -remove "$key" "$PLIST"
done
codesign --force --sign - "$APP"
echo "Built $APP"
