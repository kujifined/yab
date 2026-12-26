#!/bin/bash
# Rebuild and install this checkout. Only the app bundle is replaced.
set -euo pipefail
cd "$(dirname "$0")/../.."
name="yab Dev.app"
target="$HOME/Applications/$name"
sourceApp="$PWD/build/$name"

check_bundle() {
  test -x "$1/Contents/MacOS/yab"
  test "$(/usr/bin/plutil -extract CFBundleIdentifier raw "$1/Contents/Info.plist")" = dev.serafim.fast.dev
  /usr/bin/codesign --verify --deep --strict "$1"
}

[[ $# -le 1 ]] || exit 2
case "${1:-}" in
  "") bash scripts/personal-mac/build.sh ;;
  --built) ;;
  *) echo "Usage: $0 [--built]" >&2; exit 2 ;;
esac
check_bundle "$sourceApp"
if [[ ! -x "$sourceApp/Contents/MacOS/YabCore" ||
      ! -x "$sourceApp/Contents/Frameworks/Chromium Embedded Framework.framework/Chromium Embedded Framework" ]]; then
  echo "Missing Chromium. Run scripts/personal-mac/build.sh first." >&2
  exit 1
fi
# A stock helper works in tests with a simulated keychain but cannot serve
# a normal profile. Require the matching publisher-signed YabCore here.
core="$sourceApp/Contents/Frameworks/YabCore.app"
codesign --verify --deep --strict -R='anchor apple generic and certificate leaf[subject.OU] = "25UG4QYN9F"' "$core"
[[ "$(plutil -extract CFBundleShortVersionString raw "$core/Contents/Info.plist")" == \
   "$(plutil -extract CFBundleShortVersionString raw "$sourceApp/Contents/Info.plist")" ]]
mkdir -p "$HOME/Applications"
if [[ -L "$target" ]]; then
  echo "Refusing to replace a symlink at $target" >&2
  exit 1
elif [[ -e "$target" ]]; then
  check_bundle "$target"
  if /usr/sbin/lsof -t "$target/Contents/MacOS/yab" >/dev/null; then
    echo "Quit Yab before installing the new build." >&2
    exit 1
  fi
fi

stage="$(mktemp -d "$HOME/Applications/.yab-install.XXXXXXXX")"
/usr/bin/ditto "$sourceApp" "$stage/$name"
check_bundle "$stage/$name"
previous=""
if [[ -e "$target" ]]; then
  check_bundle "$target"
  [[ ! -L "$target" ]]
  previous="$(mktemp -d "$PWD/build/previous.XXXXXXXX")/$name"
  mv "$target" "$previous"
  echo "Previous build saved at $previous"
fi
if ! mv "$stage/$name" "$target"; then
  if [[ -n "$previous" && ! -e "$target" ]]; then mv "$previous" "$target"; fi
  exit 1
fi
rmdir "$stage"
check_bundle "$target"
echo "Installed $target"
