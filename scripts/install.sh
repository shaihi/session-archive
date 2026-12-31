#!/bin/zsh
# Builds the app.
#   scripts/install.sh             for this Mac, and installs it in /Applications
#   scripts/install.sh --homebrew  for this Mac, in dist/ (Homebrew installs it)
#   scripts/install.sh --release   to give to others: a DMG in dist/, for Apple silicon and Intel
set -euo pipefail
cd "${0:A:h}/.."
mode=${1:-}
version=$(<VERSION)
app="dist/Session Archive.app"
identifier=local.session-archive
flags=(-c release --product SessionArchive --scratch-path .build/app)
case $mode in
  --homebrew) identifier=io.github.shaihi.session-archive; flags+=(--disable-sandbox) ;;  # Homebrew has its own sandbox
  --release) identifier=io.github.shaihi.session-archive; flags+=(--arch arm64 --arch x86_64) ;;
  "") ;;
  *) echo "Unknown option: $mode" >&2; exit 1 ;;
esac

swift build $flags
rm -rf "$app" && mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
swift scripts/make-icon.swift .build/AppIcon.iconset
iconutil -c icns .build/AppIcon.iconset -o "$app/Contents/Resources/AppIcon.icns"
cp "$(swift build $flags --show-bin-path)/SessionArchive" "$app/Contents/MacOS/"
strip -Sx "$app/Contents/MacOS/SessionArchive"  # Drops debug entries, which name the folders of whoever built it
cp LICENSE "$app/Contents/Resources/LICENSE"
cp .build/app/checkouts/zstd/LICENSE "$app/Contents/Resources/LICENSE-zstd"
cat > "$app/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$identifier</string>
<key>CFBundleName</key><string>Session Archive</string>
<key>CFBundleExecutable</key><string>SessionArchive</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>$version</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
P

if [[ -n $mode ]]; then
  # Not signed with a personal certificate, which would show its owner's email address.
  codesign --force --sign - "$app"
else
  # A stable identity keeps macOS from asking for file access again after every rebuild.
  identity=$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')
  codesign --force --sign "${identity:--}" "$app"
  ditto "$app" "/Applications/Session Archive.app"
fi

if [[ $mode == --release ]]; then
  dmg="Session-Archive-$version.dmg"
  disk=$(mktemp -d)
  trap 'rm -rf "$disk"' EXIT
  ditto "$app" "$disk/Session Archive.app"
  ln -s /Applications "$disk/Applications"
  hdiutil create -quiet -ov -volname "Session Archive" -srcfolder "$disk" -fs HFS+ -format UDZO "dist/$dmg"
  (cd dist && shasum -a 256 "$dmg" > "$dmg.sha256")
  echo "Built dist/$dmg"
fi
