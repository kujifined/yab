#!/bin/bash
# Build the local Swift app and embed the matching, unmodified YabCore.
# The stock CEF SDK has no Yab Safe Storage broker for regular profiles.
set -euo pipefail
cd "$(dirname "$0")/../.."
if [[ "$(uname -m)" != arm64 ]]; then
  echo "This build requires Apple silicon and an arm64 shell." >&2
  exit 1
fi
case "${1:-}" in
  ""|--check-runtime) ;;
  *) echo "Usage: $0 [--check-runtime]" >&2; exit 2 ;;
esac
[[ $# -le 1 ]] || exit 2
version=0.67.0
build=202612251612
digest=b104f860b6bfe0ecbdcecd9e288fd45d23dae6c60bf841373a784d711b5831de
if [[ "$(tr -d '[:space:]' < VERSION)" != "$version" ]]; then
  echo "Update the official YabCore pin for the new version before building." >&2
  exit 1
fi
cache=build/.yab-runtime
archive="yab-$version-$build-arm64.zip"
mkdir -p "$cache"
if [[ ! -f "$cache/$archive" ]]; then
  for attempt in 1 2 3 4; do
    curl -fsSL --proto '=https' --proto-redir '=https' --continue-at - \
      "https://8hauzhgbhxiipn9a.public.blob.vercel-storage.com/releases/$archive" \
      -o "$cache/$archive.part" && break
  done
  echo "$digest  $cache/$archive.part" | shasum -a 256 -c -
  mv "$cache/$archive.part" "$cache/$archive"
fi
echo "$digest  $cache/$archive" | shasum -a 256 -c -
release="$cache/.$build/yab.app"
if [[ ! -d "$release" ]]; then
  ditto -x -k "$cache/$archive" "$cache/.$build"
fi
codesign --verify --strict --deep \
  -R='anchor apple generic and identifier "dev.serafim.fast" and certificate leaf[subject.OU] = "25UG4QYN9F"' "$release"
[[ "$(plutil -extract CFBundleVersion raw "$release/Contents/Info.plist")" == "$build" ]]
[[ "$(plutil -extract CFBundleShortVersionString raw "$release/Contents/Info.plist")" == "$version" ]]
[[ -x "$release/Contents/MacOS/YabCore" ]]
if [[ "${1:-}" == --check-runtime ]]; then
  echo "Verified YabCore $version ($build)"
  exit 0
fi
signing="${YAB_SIGN_IDENTITY:-Apple Development}"
if [[ "$signing" == "Apple Development" ]]; then
  count="$(security find-identity -v -p codesigning | awk '/"Apple Development:/ {n++} END {print n+0}')"
  if [[ "$count" != 1 ]]; then
    echo "Create an Apple Development certificate in Xcode or set YAB_SIGN_IDENTITY to a valid signing identity." >&2
    exit 1
  fi
fi
# Set the visible name before signing. Keep the development bundle ID,
# which selects the existing profile, keychain entries and agent socket.
YAB_TASK_NAME=Yab YAB_BUNDLE_ICON="${YAB_BUNDLE_ICON:-Icon/Branch.icon}" \
  YAB_SIGN_IDENTITY="$signing" YAB_CEF=0 YAB_UNIVERSAL=0 ./build.sh
app="build/yab Dev.app"
[[ "$(plutil -extract CFBundleName raw "$app/Contents/Info.plist")" == Yab ]]
[[ "$(plutil -extract CFBundleDisplayName raw "$app/Contents/Info.plist")" == Yab ]]
[[ "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" == dev.serafim.fast.dev ]]
[[ ! -e "$app/Contents/Frameworks/YabCore.app" ]]
# Keep all of the publisher's nested signatures and relative links intact.
ditto "$release/Contents/Frameworks" "$app/Contents/Frameworks"
ln -s ../Frameworks/YabCore.app/Contents/MacOS/YabCore "$app/Contents/MacOS/YabCore"
cp "$release/Contents/Resources/CEF-LICENSE.txt" "$app/Contents/Resources/"
codesign --force --options runtime --timestamp --entitlements yab.entitlements \
  --sign "$signing" "$app"
codesign --verify --deep --strict "$app"
echo "Built personal Yab with the official YabCore $version ($build)"
