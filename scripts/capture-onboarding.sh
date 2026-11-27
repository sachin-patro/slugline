#!/bin/zsh
# Regenerates the welcome tour screenshots (light + dark) from the real app and
# installs them into the asset catalog. Run after changing how the editor looks.
set -e
cd "$(dirname "$0")/.."
OUT="$HOME/Library/Containers/app.slugline.Slugline/Data/tmp/onboarding"
ASSETS="Slugline/Resources/Assets.xcassets/Onboarding"
xcodebuild -project Slugline.xcodeproj -scheme Slugline -configuration Debug -derivedDataPath build/DerivedData build -quiet
rm -rf "$OUT"; pkill -x Slugline || true
build/DerivedData/Build/Products/Debug/Slugline.app/Contents/MacOS/Slugline -SluglineCaptureOnboarding "$OUT" -ApplePersistenceIgnoreState YES >/dev/null 2>&1 &
for i in {1..90}; do [[ -f "$OUT/done.txt" ]] && break; sleep 1; done
sleep 1; pkill -x Slugline || true
[[ -f "$OUT/done.txt" ]] || { echo "capture did not finish"; exit 1; }
mkdir -p "$ASSETS"
echo '{ "info" : { "author" : "xcode", "version" : 1 }, "properties" : { "provides-namespace" : false } }' > "$ASSETS/Contents.json"
for light in "$OUT"/*-light.png; do
  name=$(basename "$light" -light.png)
  set="$ASSETS/$name.imageset"
  mkdir -p "$set"
  cp "$light" "$set/$name-light.png"
  cp "$OUT/$name-dark.png" "$set/$name-dark.png"
  cat > "$set/Contents.json" <<JSON
{
  "images" : [
    { "filename" : "$name-light.png", "idiom" : "universal", "scale" : "2x" },
    { "appearances" : [ { "appearance" : "luminosity", "value" : "dark" } ], "filename" : "$name-dark.png", "idiom" : "universal", "scale" : "2x" }
  ],
  "info" : { "author" : "xcode", "version" : 1 }
}
JSON
  echo "  $name"
done
echo "Installed screenshots into $ASSETS"
