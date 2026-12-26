#!/bin/bash
# Rebuild and install this checkout. Only the app bundle is replaced.
set -euo pipefail
cd "$(dirname "$0")/../.."
name="Yab.app"
target="$HOME/Applications/$name"
legacy="$HOME/Applications/yab Dev.app"
sourceApp="$PWD/build/yab Dev.app"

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
[[ "$(plutil -extract CFBundleName raw "$sourceApp/Contents/Info.plist")" == Yab ]]
[[ "$(plutil -extract CFBundleDisplayName raw "$sourceApp/Contents/Info.plist")" == Yab ]]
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
if [[ -L "$target" || -L "$legacy" ]]; then
  echo "Refusing to replace an application symlink." >&2
  exit 1
fi
current="$target"
if [[ -e "$legacy" ]]; then
  if [[ -e "$target" ]]; then
    echo "Both Yab.app and yab Dev.app exist. Move one aside before installing." >&2
    exit 1
  fi
  current="$legacy"
fi
if [[ -e "$current" ]]; then
  check_bundle "$current"
  if /usr/sbin/lsof -t "$current/Contents/MacOS/yab" >/dev/null; then
    echo "Quit Yab before installing the new build." >&2
    exit 1
  fi
fi

stage="$(mktemp -d "$HOME/Applications/.yab-install.XXXXXXXX")"
/usr/bin/ditto "$sourceApp" "$stage/$name"
check_bundle "$stage/$name"
previous=""
if [[ -e "$current" ]]; then
  check_bundle "$current"
  [[ ! -L "$current" ]]
  previous="$(mktemp -d "$PWD/build/previous.XXXXXXXX")/${current##*/}"
  mv "$current" "$previous"
  echo "Previous build saved at $previous"
fi
if [[ -e "$target" || -L "$target" ]] || ! mv "$stage/$name" "$target"; then
  if [[ -n "$previous" && ! -e "$current" && ! -L "$current" ]]; then mv "$previous" "$current"; fi
  exit 1
fi
rmdir "$stage"
check_bundle "$target"
echo "Installed $target"
