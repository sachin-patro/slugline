#!/bin/zsh
# Builds a Release copy of Slugline and installs it to ~/Applications.
set -e
cd "$(dirname "$0")/.."
xcodebuild -project Slugline.xcodeproj -scheme Slugline -configuration Release -derivedDataPath build/DerivedData build -quiet
mkdir -p "$HOME/Applications"
rm -rf "$HOME/Applications/Slugline.app"
cp -R build/DerivedData/Build/Products/Release/Slugline.app "$HOME/Applications/"
echo "Installed: $HOME/Applications/Slugline.app"
