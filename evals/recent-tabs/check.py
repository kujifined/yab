#!/usr/bin/env python3
"""Exercise the actual window key handler on both engines, in a disposable profile."""
import argparse
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import uuid

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import yab_socket as yab


def run(app, out):
    out.mkdir(exist_ok=True, parents=True)
    world = "recent-" + uuid.uuid4().hex[:8]
    sock = yab.socket_path(world)
    settings = {k: os.environ[k] for k in ("PATH", "HOME", "USER", "TMPDIR", "LANG") if k in os.environ}
    settings.update(YAB_PROBE=world, YAB_HISTORY="own", YAB_AGENTS="none")
    exe = app.resolve() / "Contents/MacOS/yab"

    def ask(verb, **args):
        reply = yab.bench(sock, verb, **args)
        if "error" in reply:
            raise RuntimeError(f"{verb} failed: {reply['error']}")
        return reply

    def chord(keys, focus=False):
        result = ask("chord", id=ids[2], keys=keys, focus=focus, chars=256, wait=.3)
        print(keys, result["recentTabs"], result["recentSelection"], result["front"].split("/")[-1], flush=True)
        return result

    def shot(name):
        ask("winshot", path=str((out / (name + ".png")).resolve()), print=True)

    def space_switch(engine):
        # Select a non-front tab in a different Space. The unsaved value
        # distinguishes going back to that live page from reopening its URL.
        home = ask("space", on=True)["current"]
        work = "Work " + engine
        assert ask("space", new=work)["current"] == work
        title = "Ledger" if engine == "chromium" else "Invoices"
        target_url = yab.url(server, "/" + title + ".html")
        (path / (title + ".html")).write_text(
            f'<!doctype html><title>{title}</title><body>{title}<input id="note"></body>')
        target = ask("open", url=target_url, plain=True, adopt=True)["id"]
        ask("wait", id=target, seconds=15)
        assert ask("page-engine", id=target)["builtEngine"] == engine
        ask("eval", id=target, js="document.querySelector('#note').value='unsaved'")
        background = ask("open", url=yab.url(server, "/3.html"), plain=True, adopt=True)["id"]
        ask("wait", id=background, seconds=15)
        history = path / "ledger.csv"
        history.write_text("url,title\n" + target_url + "," + title + "\n")
        ask("import", what="history-file", path=str(history))
        original = ask("space", to=home)
        assert original["current"] == home and target_url in original["rows"][work]
        alias = path / "alias.html"
        alias.write_text('<!DOCTYPE NETSCAPE-Bookmark-file-1>\n<DL><p>\n<DT><A HREF="'
                         + target_url + '">Budget' + engine + '</A>\n</DL><p>')
        assert ask("import", what="bookmarks-file", path=str(alias))["added"] >= 1
        chord("escape", True)
        prefix = title[:4].lower()
        for term in (prefix, "budget" + engine.lower()[0]):
            assert chord("cmd+e", True)["recentTabs"]
            for char in term:
                chord(char)
            time.sleep(.45)
            if term == prefix:
                shot("space-" + engine)
                assert chord("shift+down")["tabs"] == len(original["tabs"])
            assert chord("cmd+c")["clipboard"] == target_url
            assert not chord("return")["recentTabs"]
            time.sleep(.6)
            result = ask("space")
            copies = result["urls"].count(target_url) + sum(row.count(target_url) for row in result["rows"].values())
            active = next((tab for tab in ask("tabs")["tabs"] if tab["active"]), None)
            print(engine, term, "same tab", bool(active and active["id"] == target), "copies", copies, flush=True)
            assert result["current"] == work and copies == 1
            assert active and active["id"] == target
            assert ask("eval", id=target, js="document.querySelector('#note').value")["value"] == "unsaved"
            assert set(ask("space", to=home)["tabs"]) == set(original["tabs"])
        print("PASS cross-space switch", engine, flush=True)

    def visit_all():
        for tab in ids:
            ask("select", id=tab)
            time.sleep(.25)

    def search(word, ending):
        assert chord("cmd+e", True)["recentTabs"]
        for char in word:
            chord(char)
        time.sleep(.35)
        assert chord("cmd+c")["clipboard"].endswith(ending)
        assert not chord("escape")["recentTabs"]

    with tempfile.TemporaryDirectory() as folder, (out / (world + ".log")).open("wb") as log:
        path = Path(folder)
        for i, title in enumerate(("Notes", "Review", "Mockups", "Handbook", "Archive", "Manual")):
            (path / f"{i}.html").write_text(f"<!doctype html><title>{title}</title><body>Demo {title}</body>")
        proc = subprocess.Popen([exe, "-bench", "YES", "-welcomed", "YES"], env=settings, stdout=log, stderr=log)
        server = yab.serve_folder(folder)
        try:
            assert yab.wait_for(lambda: sock.exists() or proc.poll() is not None, seconds=30)
            assert proc.poll() is None
            ask("resize", width=920, height=680, steps=1)
            ids = []
            for i in range(3):
                tab = ask("open", url=yab.url(server, f"/{i}.html"), plain=True, adopt=True)["id"]
                ids.append(tab)
                ask("wait", id=tab, seconds=15)
            history, bookmarks = path / "history.csv", path / "bookmarks.html"
            history.write_text("url,title\n" + yab.url(server, "/4.html") + ",Archive\n")
            bookmarks.write_text(f"""<!DOCTYPE NETSCAPE-Bookmark-file-1>
<DL><p>
    <DT><A HREF="{yab.url(server, '/3.html')}">Handbook</A>
    <DT><H3>Reading</H3>
    <DL><p>
        <DT><A HREF="{yab.url(server, '/5.html')}">Manual</A>
    </DL><p>
</DL><p>""")
            for what, source in [("history-file", history), ("bookmarks-file", bookmarks)]:
                assert ask("import", what=what, path=str(source))["added"] >= 1
            ask("front")
            for engine in ("chromium", "webKit"):
                if engine == "webKit":
                    ask("chromium-drm", id=ids[2], op="site-engine", choice=engine)
                    ask("wait", id=ids[2], seconds=15)
                    time.sleep(.8)
                visit_all()
                assert ask("page-engine", id=ids[2])["builtEngine"] == engine
                # Localhost can offer developer mode on a newly created engine.
                chord("escape", True)
                result = chord("cmd+e", True)
                shot("recent-" + engine)
                assert result["recentTabs"] and result["recentSelection"] == 1
                result = chord("return")
                assert not result["recentTabs"] and result["front"].endswith("/1.html")
                visit_all()
                assert chord("cmd+e@у", True)["recentTabs"]
                assert chord("up")["recentSelection"] == 0
                assert chord("down")["recentSelection"] == 1
                assert chord("cmd+c")["clipboard"].endswith("/1.html")
                assert not chord("escape")["recentTabs"]
                search("hand", "/3.html")
                search("arch", "/4.html")
                search("not", "/0.html")
                assert chord("cmd+e", True)["recentTabs"]
                assert not chord("cmd+e")["recentTabs"]
                space_switch(engine)
                print("PASS", engine, flush=True)
            # A history entry with no open copy should still open here.
            before = ask("space")
            chord("cmd+e", True)
            for key in "arch":
                chord(key)
            time.sleep(.45)
            assert chord("return")["front"].endswith("/4.html")
            after = ask("space")
            assert after["current"] == before["current"]
            added = set(after["tabs"]) - set(before["tabs"])
            assert len(added) == 1
            # This is an ordinary browser tab opened from history. Close it
            # through the window's shortcut, then check the original row.
            ask("chord", id=added.pop(), keys="cmd+w", focus=True, wait=.4)
            assert set(ask("space")["tabs"]) == set(before["tabs"])
            print("PASS history without an open tab")
            chord("cmd+e", True)
            for key in "read":
                chord(key)
            assert chord("return")["recentTabs"]
            assert chord("cmd+c")["clipboard"].endswith("/5.html")
            chord("escape")
            print("PASS bookmark folder")
            chord("cmd+e", True)
            for key in "rev":
                chord(key)
            assert chord("shift+right")["tabs"] == 2
            chord("escape")
            chord("cmd+e", True)
            assert chord("shift+down")["tabs"] == 1
            print("PASS close shortcuts")
            chord("escape")
            extra = ask("open", url=yab.url(server, "/0.html"), plain=True, adopt=True)["id"]
            ask("wait", id=extra, seconds=15)
            assert chord("cmd+e", True)["recentTabs"]
            moved = chord("opt+n")
            assert not moved["recentTabs"] and moved["tabs"] == 0
            destination = ask("tabs", id=ids[2])["tabs"]
            assert {tab["id"] for tab in destination} == {ids[2], extra}
            print("PASS move tabs to a new window")
        finally:
            server.shutdown()
            server.server_close()
            if proc.poll() is None:
                try:
                    if sock.exists():
                        yab.bench(sock, "app-quit", timeout=3, strict=False)
                    proc.wait(timeout=6)
                except (OSError, subprocess.TimeoutExpired):
                    proc.terminate()
                    proc.wait(timeout=5)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--app", type=Path, required=True)
    parser.add_argument("--out", type=Path, default=Path("build/recent-tabs-check"))
    options = parser.parse_args()
    run(options.app, options.out)
