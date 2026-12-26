# Recent Tabs

Choose **Tabs → Recent Tabs** or press **⌘E**. Assign another shortcut in
**Settings → Shortcuts**. Site Controls remains available from the View menu.
The floating call window keeps its camera shortcut.

The panel searches all spaces in this window. It lists the current space
first, with the current tab at the top and the previous tab selected.
Press Return to switch back or type to select the first match. Search
accepts titles and URLs in either English or Russian keyboard layout.

Selecting a tab in another space switches to that space and focuses the
existing tab. If a bookmark or history entry has a different title, its
exact URL is checked again before opening a new tab. If several spaces
have the same URL, the current space takes priority. Close and move
shortcuts only affect the current space.

| Key | Action in the panel |
| --- | --- |
| ↑ or ↓ | Select a result |
| Return | Switch tabs, expand a bookmark folder or open a saved page |
| ⌘C | Copy the selected URL |
| ⇧→ | Close the selected tab |
| ⇧↓ | Close the selected tab and the open results below it |
| ⌥N | Move eligible tabs in this space into a new window |
| Escape or ⌘E | Dismiss the panel |

Results are deduplicated by URL. An open page takes precedence over a
bookmark and then a history entry. History search runs locally in two passes.
The second pass checks the full profile after typing pauses. Private tabs
only search other private tabs in the same window. Bulk close skips pins,
kept tabs, calls and tabs playing audio. Window moves leave private tabs,
shared pins, split pairs and calls in place.

## Options

Click the gear to define shortcuts, one per line. Each shortcut takes a
space-separated list of hosts or paths. The panel matches any of those
fragments, ignoring query parameters and fragments when checking scope.

```
gh github.com gist.github.com
docs developer.apple.com/documentation
```

Type `gh` to see results for that scope or `gh issue` to narrow them down.
The gear also controls shortcut hints, optional sorting of loose tabs,
duplicate handling and a tab limit. All automatic tab changes start off.
Use **Done** to return to search.

## Developer check

The behavior is modeled on [Recent-tabs 1.6.1](https://github.com/sergcen/recent-tabs/tree/dae31f7).
The implementation is part of Yab and uses no extension service worker.
Run the two-engine check with a development app containing YabCore.

```sh
python3 evals/recent-tabs/check.py --app 'build/yab Dev.app'
```

It creates a separate test profile, serves local pages, brings the test
window forward and records screenshots under `build/recent-tabs-check`.
