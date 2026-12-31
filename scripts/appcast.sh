#!/bin/zsh
# Signs the DMG in dist/ and writes dist/appcast.xml, which installed copies read to find the new version.
# Upload both to the same GitHub release. The key comes from the Keychain, or from a file given as the first argument.
set -euo pipefail
cd "${0:A:h}/.."
version=$(<VERSION)
file="Session-Archive-$version.dmg"
tools=.build/app/artifacts/sparkle/Sparkle/bin
key=(--account session-archive)
[[ -n ${1:-} ]] && key=(--ed-key-file "$1")

rm -f dist/appcast.xml  # One left from an earlier version must not be uploaded by mistake

# Prints: sparkle:edSignature="..." length="..."
signature=$("$tools/sign_update" $key "dist/$file")
[[ $signature == *edSignature=* ]] || { echo "Could not sign $file" >&2; exit 1; }
# Installed copies accept only the key they were built with, so check against the one in the app.
swift scripts/check-signature.swift "dist/$file" "$(sed -E 's/.*edSignature="([^"]*)".*/\1/' <<< $signature)" \
  "$(plutil -extract SUPublicEDKey raw "dist/Session Archive.app/Contents/Info.plist")"
notes=$(awk -v heading="## $version " 'index($0, heading) == 1 {on = 1; next} /^## / {on = 0} on' CHANGELOG.md)
[[ -n ${notes//[[:space:]]/} ]] || { echo "CHANGELOG.md has nothing about $version" >&2; exit 1; }

cat > dist/appcast.xml <<X
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel>
<title>Session Archive</title>
<item>
<title>$version</title>
<pubDate>$(LC_ALL=C date "+%a, %d %b %Y %H:%M:%S %z")</pubDate>
<sparkle:version>$version</sparkle:version>
<sparkle:minimumSystemVersion>15.0</sparkle:minimumSystemVersion>
<description sparkle:format="markdown"><![CDATA[$notes]]></description>
<enclosure url="https://github.com/shaihi/session-archive/releases/download/v$version/$file" $signature type="application/octet-stream"/>
</item>
</channel></rss>
X
xmllint --noout dist/appcast.xml
echo "Wrote dist/appcast.xml"
