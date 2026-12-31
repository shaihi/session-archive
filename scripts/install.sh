#!/bin/zsh
# Builds the app.
#   scripts/install.sh            for this Mac, and installs it in /Applications
#   scripts/install.sh --release  to give to others, in dist/: a DMG of the app and a zip of the command alone, for Apple silicon and Intel
set -euo pipefail
umask 022
cd "${0:A:h}/.."
mode=${1:-}
version=$(<VERSION)
app="dist/Session Archive.app"
identifier=local.session-archive
flags=(-c release --scratch-path .build/app)
case $mode in
  --release) identifier=io.github.shaihi.session-archive; flags+=(--arch arm64 --arch x86_64) ;;
  "") ;;
  *) echo "Unknown option: $mode" >&2; exit 1 ;;
esac

swift build $flags
rm -rf "$app" && mkdir -p "$app/Contents/"{MacOS,Helpers,Resources}
swift scripts/make-icon.swift .build/AppIcon.iconset
iconutil -c icns .build/AppIcon.iconset -o "$app/Contents/Resources/AppIcon.icns"
built=$(swift build $flags --show-bin-path)
cp "$built/SessionArchive" "$app/Contents/MacOS/"
cp "$built/session-archive" "$app/Contents/Helpers/"
strip -Sx "$app/Contents/MacOS/SessionArchive" "$app/Contents/Helpers/session-archive"  # Drops debug entries, which name the folders of whoever built it
cp LICENSE "$app/Contents/Resources/LICENSE"
cp .build/app/checkouts/zstd/LICENSE "$app/Contents/Resources/LICENSE-zstd"
cp .build/app/checkouts/swift-argument-parser/LICENSE.txt "$app/Contents/Resources/LICENSE-swift-argument-parser"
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

chmod -R a+rX "$app"  # Everyone on the Mac may open it, not just whoever built it

sign() {  # The command inside the app first: the app's signature covers it
  codesign --force --identifier "$identifier.command" --sign "$1" "$app/Contents/Helpers/session-archive"
  codesign --force --sign "$1" "$app"
}

if [[ -n $mode ]]; then
  # Not signed with a personal certificate, which would show its owner's email address.
  sign -
else
  # A stable identity keeps macOS from asking for file access again after every rebuild.
  identity=$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')
  sign "${identity:--}"
  ditto "$app" "/Applications/Session Archive.app"
fi

if [[ $mode == --release ]]; then
  name="Session-Archive-$version"
  disk=$(mktemp -d)
  trap 'rm -rf "$disk"' EXIT
  ditto "$app" "$disk/Session Archive.app"
  ln -s /Applications "$disk/Applications"
  hdiutil create -quiet -ov -volname "Session Archive" -srcfolder "$disk" -fs HFS+ -format UDZO "dist/$name.dmg"
  tool="$disk/session-archive"
  mkdir "$tool" && cp "$app/Contents/Helpers/session-archive" "$app"/Contents/Resources/LICENSE* "$tool/"
  ditto -c -k --norsrc --noextattr --keepParent "$tool" "dist/$name-CLI.zip"
  (cd dist && for file in $name.dmg $name-CLI.zip; do shasum -a 256 $file > $file.sha256; done)
  echo "Built dist/$name.dmg and dist/$name-CLI.zip"
fi
