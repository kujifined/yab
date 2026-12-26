#!/bin/bash
# Keep the personal development build for use on another Mac.
set -euo pipefail
cd "$(dirname "$0")/../.."
app="build/yab Dev.app"
info="$app/Contents/Info.plist"
version=$(plutil -extract CFBundleShortVersionString raw "$info")
build=$(plutil -extract CFBundleVersion raw "$info")
[[ "$version" == "$(tr -d '[:space:]' < VERSION)" && "$build" =~ ^[0-9]{12}$ ]]
[[ "$(plutil -extract CFBundleIdentifier raw "$info")" == dev.serafim.fast.dev ]]
[[ "$(plutil -extract CFBundleName raw "$info")" == Yab ]]
[[ "$(plutil -extract CFBundleDisplayName raw "$info")" == Yab ]]
[[ "$(lipo -archs "$app/Contents/MacOS/yab")" == arm64 ]]
[[ -x "$app/Contents/MacOS/YabCore" ]]
codesign --verify --deep --strict "$app"
codesign --verify --deep --strict -R='anchor apple generic and certificate leaf[subject.OU] = "25UG4QYN9F"' "$app/Contents/Frameworks/YabCore.app"
python3 - "$info" <<'PY'
import plistlib, sys
from pathlib import Path
info = Path(sys.argv[1])
settings = plistlib.loads(info.read_bytes())
if any(key in settings for key in ("YABGoogleClientSecret", "YABGoogleClientID", "YabDebug", "YabFeed")):
    sys.exit("Use a development bundle without OAuth configuration, debug settings or a feed.")
root = info.parent.parent.resolve()
for path in root.rglob("*"):
    if path.name in {"Cookies", "History", "Login Data", "Local State", "Preferences", ".env",
                     ".git", "session.json", "embedded.provisionprofile"}:
        sys.exit("Unexpected files in development bundle.")
    if path.is_symlink() and (not path.exists() or root not in path.resolve().parents):
        sys.exit("The app contains an external or broken symlink.")
PY
name="personal-mac-$version-$build-arm64.zip"
out="build/personal-archives"
mkdir -p "$out"
if [[ -e "$out/$name" || -e "$out/$name.sha256" ]]; then
  echo "An archive or checksum for this build already exists." >&2
  exit 1
fi
work=$(mktemp -d "$out/check.XXXXXXXX")
# Use the installed filename inside the ZIP, leaving the build tree intact.
ditto "$app" "$work/Yab.app"
ditto -c -k --norsrc --noextattr --noacl --keepParent "$work/Yab.app" "$work/$name"
rm -r "$work/Yab.app"
ditto -x -k "$work/$name" "$work/restored"
restored="$work/restored/Yab.app"
codesign --verify --deep --strict "$restored"
cmp "$info" "$restored/Contents/Info.plist"
cmp "$app/Contents/MacOS/yab" "$restored/Contents/MacOS/yab"
mv "$work/$name" "$out/"
(cd "$out" && shasum -a 256 "$name" > "$name.sha256" && shasum -a 256 -c "$name.sha256")
echo "Archive: $out/$name"
echo "Verified copy: $restored"
