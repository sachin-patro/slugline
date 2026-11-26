#!/bin/zsh
# Builds Slugline (Debug) and runs the in-app end-to-end self-test.
# Output (report + window snapshots) lands in the app's sandbox container.
set -e
cd "$(dirname "$0")/.."
OUT="$HOME/Library/Containers/app.slugline.Slugline/Data/tmp/selftest"
xcodebuild -project Slugline.xcodeproj -scheme Slugline -configuration Debug -derivedDataPath build/DerivedData build -quiet
rm -rf "$OUT"
pkill -x Slugline || true
build/DerivedData/Build/Products/Debug/Slugline.app/Contents/MacOS/Slugline -SluglineSelfTest "$OUT" >/dev/null 2>&1 &
for i in {1..60}; do [[ -f "$OUT/report.txt" ]] && break; sleep 1; done
sleep 1; pkill -x Slugline || true
cat "$OUT/report.txt"
echo "Snapshots: $OUT"
grep -q "ALL PASSED" "$OUT/report.txt"
