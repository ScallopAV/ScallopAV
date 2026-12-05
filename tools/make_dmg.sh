#!/bin/sh
# Builds releases/VERSION/ScallopAV.dmg and its SHA-256 checksum from a fresh, never-run
# copy of the app.
# Usage: tools/make_dmg.sh VERSION      (for example v0.9.0)
# Finder is used to lay out the window, so macOS may ask permission to control it.
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="$1"
case "$VERSION" in v[0-9]*) ;; *) echo "Usage: tools/make_dmg.sh VERSION   (for example v0.9.0)"; exit 1;; esac
OUTDIR="$ROOT/releases/$VERSION"
VOL="ScallopAV"
[ -e "/Volumes/$VOL" ] && { echo "Eject the mounted $VOL disk first."; exit 1; }
WORK=$(mktemp -d "${TMPDIR:-/tmp}/dmg.XXXXXX")
trap 'hdiutil detach "/Volumes/$VOL" -quiet 2>/dev/null || true; rm -rf "$WORK"' EXIT

mkdir -p "$WORK/src" "$WORK/stage/.background" "$OUTDIR"
# Build from a clean copy of the sources in a temporary folder, so no project path ends up in the app.
cp -X -R "$ROOT/app" "$ROOT/tools" "$ROOT/LICENSE" "$WORK/src/"
"$WORK/src/tools/build.sh" "$WORK/build" >/dev/null 2>&1
cp -R "$WORK/build/ScallopAV.app" "$WORK/stage/"
ln -s /Applications "$WORK/stage/Applications"
swift "$ROOT/tools/make_dmg_background.swift" "$WORK/bg.png" 1
swift "$ROOT/tools/make_dmg_background.swift" "$WORK/bg@2x.png" 2
tiffutil -cathidpicheck "$WORK/bg.png" "$WORK/bg@2x.png" -out "$WORK/stage/.background/bg.tiff" >/dev/null 2>&1
xattr -cr "$WORK/stage"

hdiutil create -quiet -volname "$VOL" -srcfolder "$WORK/stage" -fs HFS+ -format UDRW \
        -size 40m "$WORK/rw.dmg"
hdiutil attach -quiet -readwrite -noverify -noautoopen "$WORK/rw.dmg"
osascript <<'OSA'
with timeout of 60 seconds
	tell application "Finder"
		tell disk "ScallopAV"
			open
			set current view of container window to icon view
			set toolbar visible of container window to false
			set statusbar visible of container window to false
			set bounds of container window to {200, 120, 840, 548}
			set opts to icon view options of container window
			set arrangement of opts to not arranged
			set icon size of opts to 128
			set text size of opts to 13
			set background picture of opts to file ".background:bg.tiff"
			set position of item "Applications" to {470, 215}
			set position of item "ScallopAV.app" to {170, 215}
			close
			open
			delay 2
			set layout to {position of item "Applications", position of item "ScallopAV.app"}
			close
		end tell
	end tell
end timeout
return layout
OSA
sync; sleep 2
rm -rf "/Volumes/$VOL/.fseventsd" "/Volumes/$VOL/.Trashes"
hdiutil detach -quiet "/Volumes/$VOL"
# Finder rewrites .DS_Store until the disk is ejected, so scrub it on a hidden remount.
mkdir "$WORK/mnt"
hdiutil attach -quiet -readwrite -noverify -nobrowse -mountpoint "$WORK/mnt" "$WORK/rw.dmg"
perl "$ROOT/tools/scrub_dsstore.pl" "$WORK/mnt/.DS_Store" "$(cd "$WORK" && pwd -P)"
rm -rf "$WORK/mnt/.fseventsd"
hdiutil detach -quiet "$WORK/mnt"
rm -f "$OUTDIR/$VOL.dmg" "$OUTDIR/$VOL.dmg.sha256"
hdiutil convert -quiet "$WORK/rw.dmg" -format UDZO -imagekey zlib-level=9 -o "$OUTDIR/$VOL.dmg"
# The checksum file names the DMG without a folder, so "shasum -c" works next to the download.
(cd "$OUTDIR" && shasum -a 256 "$VOL.dmg" > "$VOL.dmg.sha256")
echo "Built $OUTDIR/$VOL.dmg"
cat "$OUTDIR/$VOL.dmg.sha256"
