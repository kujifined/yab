# Install the personal Mac build

This fork of [Yab](https://github.com/yetanotherbrowser/yab) runs on an
Apple silicon Mac with macOS 15.4 or later. It uses Chromium by default
and keeps WebKit available for individual sites. Press **⌘E**, then
**Return**, to go back to the previous tab. [Recent Tabs](recent-tabs.md)
also searches bookmarks and history.

The personal build appears as **Yab** with the blue [Branch icon](../Icon/Branch.icon)
in Finder and the Dock. It keeps the existing development profile, keychain
and `yab-dev` command. To restore the icon after choosing another Dock icon,
select **Dev** in **Settings → Appearance → App Icon**.

## Use the saved app

1. Sign in to GitHub with the account that owns this fork. Open
   [Releases](https://github.com/kujifined/yab/releases) and look for the
   personal Mac draft. Keep it as a draft for personal use.
2. Download the `personal-mac-…-arm64.zip` asset and its matching
   `.zip.sha256` file into the same folder. From that folder, run
   `shasum -a 256 -c personal-mac-*.zip.sha256` and check for `OK`.
3. Unzip the app in Finder. Quit the old personal copy (`yab Dev.app` or
   `Yab.app`) and move it to a backup folder. Keep any official installation
   separate. Move the extracted `Yab.app` into `~/Applications` and open it.
   This development build has no automatic updates. If macOS blocks the
   development signature, use the source build below.

When upgrading from `yab Dev.app`, check any pinned Dock shortcut. If it
points to the backup, remove that shortcut and pin the new `Yab.app`.
Update any integrations that still use the old executable path. The
`yab-dev` command refreshes its own path when the browser starts.

The archive contains just the app. A new Mac starts with its own profile.
Import bookmarks and passwords locally if needed. To require approval for
saved passwords, enable **Settings → Passwords → Ask for Touch ID before
filling** on each Mac. Approval lasts up to five minutes and ends when the
Mac locks. Leave the old Recent-tabs extension off if you install it.

## Build from source

Install Xcode 26 or later and open it once. Create an Apple Development
signing certificate in Xcode's account settings. If more than one identity
is available, set `YAB_SIGN_IDENTITY` to the desired signing identity.
Run the following from a native arm64 shell with Git and Python 3 available.

```sh
git clone https://github.com/kujifined/yab.git
cd yab
bash scripts/personal-mac/install.sh
open "$HOME/Applications/Yab.app"
```

The installer builds the app from this checkout, validates the upstream
runtime archive against its pinned SHA-256 and verifies the publisher's
signature. It embeds the matching YabCore and Chromium framework, signs
the app locally and installs it into `~/Applications`. It keeps the old
app under `build/previous.*` and leaves the profile alone.

## Verify or save another build

Run these commands from the repository root. The build directory keeps
the upstream filename `yab Dev.app`. Installation and the ZIP use `Yab.app`.
The test opens a disposable browser window with local pages and exercises
both engines.

```sh
bash scripts/personal-mac/build.sh
python3 evals/recent-tabs/check.py --app 'build/yab Dev.app'
bash scripts/personal-mac/archive.sh
```

The last command checks a round trip through ZIP and writes the archive
and checksum under `build/personal-archives/`. It does not upload anything.
Use `bash scripts/personal-mac/install.sh --built` to install the tested
copy. Keep personal builds for your own use. See the upstream
[trademarks](../TRADEMARKS.md), [license](../LICENSE) and
[third-party notices](../THIRD_PARTY_NOTICES.md).
