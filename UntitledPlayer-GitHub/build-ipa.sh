#!/bin/bash
# Builds UntitledPlayer.ipa, unsigned, ready to sign with a tool such as Sideloadly.
set -e
cd "$(dirname "$0")"
rm -rf build UntitledPlayer.ipa
if ! xcodebuild -project LocalMusic.xcodeproj -target LocalMusic -configuration Release -sdk iphoneos \
  SYMROOT="$PWD/build" CODE_SIGNING_ALLOWED=NO \
  OTHER_SWIFT_FLAGS="-file-prefix-map \"$PWD\"=." build > build.log 2>&1; then
  grep -E "error:" build.log | sort -u | head -40
  exit 1
fi
mkdir -p build/Payload
cp -R build/Release-iphoneos/LocalMusic.app build/Payload/
# Leaves out debug details, which include the folder this was built in
strip -Sx build/Payload/LocalMusic.app/LocalMusic
(cd build && zip -qry ../UntitledPlayer.ipa Payload)
echo "Done: UntitledPlayer.ipa"
