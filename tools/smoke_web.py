#!/usr/bin/env python3
"""Web smoke for docs/index.html (bot-side check, needs Python Playwright
with chromium; BROWSERS="chromium firefox webkit" and VIEWPORTS env widen it).
Run after ./build.sh:

    python3 tools/smoke_web.py [shots-dir]

Serves the repo on 127.0.0.1, then per browser and viewport checks: no
console errors, stamp equals docs/version.txt, 32 pieces drawn matching the
FEN from Ada, no horizontal scroll, BOARD flips, a flag switches labels to
German, F9 downloads a poncelet-report v1 JSON, and the wasm loads from a
file served as application/wasm and as application/octet-stream.
Game (seed 12345): Play runs fitness Auto moves with the expected seeded SAN
line, the engine panel shows "x (1 of n)", pause stops moves and clocks and
downloads one compact file per side, nav replays (view only), Play resumes;
at 1280x800 also a human move by clicks, the Resign button with its
confirmation, the seed field next to NEW and the "Report" button (v0.10),
the "Debug" toggle (v0.9: replaces "Auto resigns"; 100 ms
thinks, files flagged debug), and a full Auto game (seed 6) that
ends "Black resigns 1-0" (status, scoresheet, two end-of-game files with the
resignation scores).
"""
import functools
import http.server
import json
import os
import sys
import threading

from playwright.sync_api import sync_playwright

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SHOTS = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "test-shots")
WASM = os.path.join(ROOT, "obj", "wasm", "chess.wasm")
VIEWPORTS = [tuple(map(int, v.split("x"))) for v in os.environ.get("VIEWPORTS", "1280x800").split()]
SEED_LINE = ["d4", "Nf6", "e3", "e6", "c3", "Bd6"]  # ?seed=12345&nodes=20000 = tools/selfplay_wasm.js 1 12345 10 20000
FULL_SEED, FULL_RESULT, FULL_PLIES = 12, "1-0", 65          # node tools/selfplay_wasm.js 1 7 10 20000
FIXED = "&nodes=20000"
REQUIRED = ["schema", "stamp", "seeds", "test_key", "expected", "replay",
            "state_hash", "events", "errors", "environment", "custom"]


class Handler(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        for prefix, mime in (("/wasm-a/", "application/wasm"),
                             ("/wasm-o/", "application/octet-stream")):
            if self.path.startswith(prefix):
                data = open(WASM, "rb").read()
                self.send_response(200)
                self.send_header("Content-Type", mime)
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)
                return
        super().do_GET()


def placement_from_dom(page):
    return page.evaluate("""() => {
      const L = " PNBRQKpnbrqk";
      let rows = [];
      for (let r = 8; r >= 1; r--) {
        let s = "", run = 0;
        for (const f of "abcdefgh") {
          const p = document.querySelector('[data-sq="' + f + r + '"] .pc');
          if (!p) { run++; continue; }
          if (run) { s += run; run = 0; }
          s += L[Number(p.dataset.code)];
        }
        if (run) s += run;
        rows.push(s);
      }
      return rows.join("/");
    }""")


def side_file_ok(path, side, version):
    rep = json.load(open(path))
    c = rep.get("custom", {})
    return (all(k in rep for k in REQUIRED) and rep["stamp"] == version and c.get("side") == side
            and len(c.get("W", [])) == 19 and len(c.get("Wh", "")) == 16 and len(c.get("th", [])) >= 1
            and all(len(r) in (4, 9) for r in c["th"]) and c.get("tot_ms", -1) >= 0 and c.get("max_d", 0) >= 1
            and all(r[5] >= 1 and r[6] >= 1 for r in c["th"] if len(r) == 9)
            and any(">" in r[7] for r in c["th"] if len(r) == 9)), os.path.getsize(path)


def game_checks(page, checks, name, w, h, downloads, version):
    page.click("#navPlay")
    page.wait_for_function("adaChess.plies() >= 6", timeout=10000)
    checks["Play runs Auto moves"] = page.evaluate("adaChess.running()") == 1
    sans = page.evaluate("adaChess.sans()")
    checks["seeded SAN line"] = sans[:6] == SEED_LINE
    cells = page.evaluate("[...document.querySelectorAll('#moveBody td.mv')].slice(0, 3).map(c => c.textContent)")
    head = page.evaluate("[...document.querySelectorAll('#moveBody table.sheet th')].slice(0, 3).map(c => c.textContent)")
    checks["scoresheet '# | White | Black' with 1.d4 Nf6 2.e3"] = head == ["#", "White", "Black"] and cells == ["d4", "Nf6", "e3"]
    checks["header 'Limit: 10 min'"] = page.inner_text("#level").startswith("Limit: 10 min")
    checks["worker answers (fixed nodes = same moves as Node)"] = (
        page.evaluate("adaChess.engineMode()") == "worker" and page.evaluate("adaChess.workerMoves()") >= 5)
    page.wait_for_selector("#thinkOv.show", timeout=10000)
    ov = page.inner_text("#thinkOv")
    checks["overlay 'White/Black thinking…'"] = ov.startswith("White thinking") or ov.startswith("Black thinking")
    before = len(downloads)
    with page.expect_download():
        page.click("#navPlay")
    page.wait_for_timeout(800)
    new = downloads[before:]
    names = sorted(d.suggested_filename for d in new)
    oks = [side_file_ok(d.path(), "b" if "-b-" in d.suggested_filename else "w", version) for d in new]
    checks["pause downloads w + b side files"] = (len(new) == 2 and names[0].startswith("ada-chess-b-v")
        and names[1].startswith("ada-chess-w-v") and all(o[0] for o in oks))
    print("     pause files:", names, [o[1] for o in oks], "bytes")
    n = page.evaluate("adaChess.plies()")
    c0 = page.evaluate("adaChess.clock(0) + adaChess.clock(1)")
    page.wait_for_timeout(1200)
    checks["pause stops moves and clocks"] = (
        page.evaluate("adaChess.running()") == 0 and page.evaluate("adaChess.plies()") == n
        and page.evaluate("adaChess.clock(0) + adaChess.clock(1)") == c0 and c0 < 1_200_000)
    page.click("#navStart")
    start_ok = page.evaluate("adaChess.viewPly()") == 0 and placement_from_dom(page) == "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR"
    page.click("#navFwd")
    fwd_ok = page.evaluate("adaChess.viewPly()") == 1 and "Viewing move 1" in page.inner_text("#stText")
    page.click("#navBack")
    back_ok = page.evaluate("adaChess.viewPly()") == 0
    page.click("#navEnd")
    checks["nav |< > < >| (view only)"] = (start_ok and fwd_ok and back_ok
        and page.evaluate("adaChess.viewPly()") == n and page.evaluate("adaChess.plies()") == n)
    page.click("#navStart")
    page.click("#navPlay")
    page.wait_for_function(f"adaChess.plies() >= {n + 2}", timeout=10000)
    checks["Play resumes from the latest move"] = page.evaluate("adaChess.viewPly() === adaChess.plies()")
    if (w, h) == (1280, 800):
        page.wait_for_function("adaChess.plies() >= 14", timeout=20000)
        with page.expect_download():
            page.click("#navPlay")
        page.wait_for_timeout(500)
        # time mode (real clock budget): live engine panel and overlay with depth
        page.goto(page.url.split("?")[0] + "?seed=12345")
        page.wait_for_function("window.adaChess && adaChess.ready && adaChess.engineMode() === 'worker'", timeout=15000)
        page.click("#navPlay")
        page.wait_for_function("document.querySelector('#engInfo').textContent.includes('thinking')"
                               " && document.querySelector('#thinkOv').textContent.includes('depth')", timeout=20000)
        page.wait_for_timeout(3000)
        think = page.inner_text("#engInfo")
        checks["time mode: live panel (1 of n), score, depth, nodes, expects + overlay depth"] = (
            " (1 of " in page.inner_text("#engBest") and page.inner_text("#engEval").startswith("score ")
            and "depth " in think and " nodes" in think and "depth" in page.inner_text("#thinkOv"))
        print("     think:", page.inner_text("#thinkOv"), "|", page.inner_text("#engBest"), "|", page.inner_text("#engEval"), "|", think)
        page.screenshot(path=os.path.join(SHOTS, f"{name}-{w}x{h}-thinking.png"))
        page.click("#navPlay")
        # human plays White by clicks
        page.click("#btnNew")
        page.uncheck("#autoW")
        page.click('[data-sq="e2"]')
        tgt = page.locator('[data-sq="e4"].tgt').count() == 1
        page.click('[data-sq="e4"]')
        page.wait_for_function("adaChess.plies() >= 2", timeout=30000)
        checks["human move e2-e4 by clicks, Black replies"] = tgt and page.evaluate("adaChess.sans()[0]") == "e4"
        # v0.9: Auto always resigns; the 'Debug' toggle (off by default) replaces 'Auto resigns'
        checks["'Debug' toggle replaces 'Auto resigns': off by default, Auto resigns always on"] = (
            page.locator("#autoR").count() == 0 and not page.is_checked("#dbgT")
            and page.evaluate("adaChess.debug()") == 0 and page.evaluate("adaChess.autoResign()") == 1
            and page.inner_text("label:has(#dbgT)").strip() == "Debug")
        page.wait_for_function("adaChess.plies() >= 2 && !document.querySelector('#btnResign').disabled", timeout=30000)
        page.click("#btnResign")
        ask = page.inner_text("#rsAsk")
        page.click("#rsNo")
        still = page.evaluate("adaChess.status()") == 0
        page.click("#btnResign")
        before = len(downloads)
        page.click("#rsYes")
        page.wait_for_function("adaChess.status() === 13", timeout=5000)
        page.wait_for_timeout(800)
        new = downloads[before:]
        why = []
        for d in new:
            j = json.load(open(d.path()))
            why.append((j["custom"]["why"], j["custom"].get("resign", {}).get("by")))
        checks["Resign button + confirm: 'White resigns', 0-1, files say white_resigns"] = (
            ask == "Resign this game for White?" and still
            and page.inner_text("#stText").startswith("0-1 White resigns")
            and page.inner_text("#moveResult").strip() == "White resigns 0-1"
            and len(new) == 2 and all(w == ("white_resigns", "human") for w in why)
            and page.is_disabled("#btnResign"))
        print("     resign:", ask, "|", page.inner_text("#moveResult"), why)
        page.check("#autoW")
        page.click("#btnNew")
        # v0.9 Debug: fixed ~100 ms thinks whatever the clock; files say debug: true
        page.check("#dbgT")
        page.click("#btnNew")
        dbg_on = page.evaluate("adaChess.debug()") == 1
        page.click("#navPlay")
        page.wait_for_function("adaChess.plies() >= 12", timeout=15000)
        before = len(downloads)
        with page.expect_download():
            page.click("#navPlay")
        page.wait_for_timeout(800)
        new = downloads[before:]
        dfiles = [json.load(open(d.path()))["custom"] for d in new]
        thinks = [r[1] for f in dfiles for r in f["th"] if len(r) == 9]
        checks["Debug: ~100 ms per Auto move, files carry debug: true"] = (
            dbg_on and len(dfiles) == 2 and all(f.get("debug") is True for f in dfiles)
            and thinks and max(thinks) <= 400)
        print("     debug thinks (ms):", thinks[:12])
        page.uncheck("#dbgT")
        page.click("#btnNew")
        checks["Debug off again"] = page.evaluate("adaChess.debug()") == 0
        # v0.10: F9 button says "Report"; a seed typed next to NEW applies to the next new game once
        page.fill("#seedIn", "4242")
        page.click("#btnNew")
        typed = page.evaluate("adaChess.seed()") == 4242 and page.input_value("#seedIn") == ""
        page.click("#btnNew")
        checks["'Report' button; seed field applies to the next NEW once"] = (
            page.inner_text("#btnDebug").strip() == "Report" and typed
            and page.evaluate("adaChess.seed()") != 4242
            and page.get_attribute("#seedIn", "placeholder") == "random")
        # full Auto game to a result (fixed nodes, so the game is known)
        page.goto(page.url.split("?")[0] + f"?seed={FULL_SEED}{FIXED}")
        page.wait_for_function("window.adaChess && window.adaChess.ready", timeout=15000)
        before = len(downloads)
        page.click("#navPlay")
        page.wait_for_function("adaChess.result() > 0", timeout=400000)
        page.wait_for_timeout(1000)
        new = downloads[before:]
        checks[f"full Auto game ends {FULL_RESULT} (Black resigns) in {FULL_PLIES} plies"] = (
            page.evaluate("adaChess.plies()") == FULL_PLIES
            and page.inner_text("#stText").startswith(FULL_RESULT)
            and page.inner_text("#stText").startswith("1-0 Black resigns")
            and page.inner_text("#moveResult").strip() == "Black resigns 1-0")
        page.screenshot(path=os.path.join(SHOTS, f"{name}-{w}x{h}-resigns.png"))
        files = [json.load(open(d.path()))["custom"] for d in new]
        checks["Auto resignation: files record black_resigns + the 5 scores <= -700"] = (
            len(files) == 2 and all(f["why"] == "black_resigns" and f["resign"]["by"] == "auto"
                                    and len(f["resign"]["scores"]) == 5
                                    and all(x <= -700 for x in f["resign"]["scores"]) for f in files))
        print("     auto resign:", page.inner_text("#moveResult"), files[0]["resign"] if files else None)
        page.wait_for_timeout(1500)
        rep_state = page.evaluate("adaChess.buildReport()")["state"]
        checks["game end downloads w + b side files exactly once, state.ended"] = (
            len(new) == 2 and len(downloads[before:]) == 2
            and all(side_file_ok(d.path(), "b" if "-b-" in d.suggested_filename else "w", version)[0] for d in new)
            and rep_state.get("ended") is True and rep_state.get("game_over") is True)
        print("     end files:", [(d.suggested_filename, os.path.getsize(d.path())) for d in new])
        # scoresheet: moves 26+ in a second block beside the first; clicking a cell navigates
        tables = page.evaluate("document.querySelectorAll('#moveBody .pair table.sheet').length")
        second = page.evaluate("document.querySelectorAll('#moveBody table.sheet')[1]?.querySelector('td.no')?.textContent")
        page.click("#moveBody td[data-ply='19']")
        clicked = page.evaluate("document.querySelector('#moveBody td.cur')?.dataset.ply") == "19"
        page.click("#navFwd")
        fwd = page.evaluate("document.querySelector('#moveBody td.cur')?.dataset.ply") == "20"
        page.click("#navEnd")
        checks["scoresheet: 2nd block from move 26, click + nav move the highlight"] = (
            tables >= 2 and second == "26" and clicked and fwd)
        print("     scoresheet:", tables, "blocks, second starts", second, "click", clicked, "fwd", fwd)
        for d in new:
            d.save_as(os.path.join(SHOTS, d.suggested_filename))


def main():
    os.makedirs(SHOTS, exist_ok=True)
    server = http.server.ThreadingHTTPServer(
        ("127.0.0.1", 0), functools.partial(Handler, directory=ROOT))
    threading.Thread(target=server.serve_forever, daemon=True).start()
    base = f"http://127.0.0.1:{server.server_port}/docs/index.html"
    version = open(os.path.join(ROOT, "docs", "version.txt")).read().strip()
    results, failures = [], 0
    with sync_playwright() as pw:
        for name in os.environ.get("BROWSERS", "chromium").split():
            browser = getattr(pw, name).launch()
            for (w, h) in VIEWPORTS:
                checks = {}
                ctx = browser.new_context(viewport={"width": w, "height": h},
                                          accept_downloads=True)
                page = ctx.new_page()
                downloads = []
                page.on("download", lambda d: downloads.append(d))
                errs = []
                page.on("console", lambda m: errs.append(m.text) if m.type == "error" else None)
                page.on("pageerror", lambda e: errs.append(str(e)))
                page.goto(base + "?seed=12345" + FIXED)
                page.wait_for_function("window.adaChess && window.adaChess.ready", timeout=15000)
                page.wait_for_function("window.adaChess.versionCheck !== 'pending'", timeout=15000)
                checks["stamp = version.txt"] = (
                    page.inner_text("#stamp").strip() == version
                    and page.evaluate("adaChess.versionCheck") == "match")
                fen = page.evaluate("adaChess.fen()")
                checks["32 pieces match Ada FEN"] = (
                    page.locator(".pc").count() == 32
                    and placement_from_dom(page) == fen.split(" ")[0])
                checks["no horizontal scroll"] = page.evaluate(
                    "document.documentElement.scrollWidth <= innerWidth")
                if (w, h) == (1280, 800):
                    page.screenshot(path=os.path.join(SHOTS, f"{name}-{w}x{h}.png"))
                page.click("#btnBoard")
                page.wait_for_timeout(400)
                flipped = page.evaluate("document.querySelector('#board .sq').dataset.sq") == "h1"
                page.click("#btnBoard")
                page.wait_for_timeout(400)
                checks["BOARD flips"] = flipped and page.evaluate(
                    "document.querySelector('#board .sq').dataset.sq") == "a8"
                page.click('.flag[data-lang="de"]')
                checks["flag switches to German"] = (
                    page.inner_text("#btnNew").strip() == "NEU"
                    and page.evaluate("document.documentElement.lang") == "de")
                if (w, h) != (1280, 800):
                    page.screenshot(path=os.path.join(SHOTS, f"{name}-{w}x{h}-de.png"), full_page=True)
                page.click('.flag[data-lang="en-GB"]')
                if (w, h) != (320, 640):
                    game_checks(page, checks, name, w, h, downloads, version)
                sound_before = page.inner_text("#btnSound")
                page.click("#btnSound")
                checks["Sound toggle"] = page.inner_text("#btnSound") != sound_before
                page.keyboard.press("F9")
                page.fill("#rpExpected", "smoke: nothing wrong expected")
                with page.expect_download() as dl:
                    page.click("#rpSave")
                path = dl.value.path()
                rep = json.load(open(path))
                checks["F9 report fields"] = (
                    all(k in rep for k in REQUIRED)
                    and rep["schema"] == {"name": "poncelet-report", "version": 1}
                    and rep["stamp"] == version
                    and dl.value.suggested_filename.startswith("ada-chess-report-v" + version.split(" ")[0][1:] + "-"))
                if (w, h) == (1280, 800):
                    for prefix in ("wasm-a", "wasm-o"):
                        page.goto(base + f"?wasm=/{prefix}/chess.wasm")
                        page.wait_for_function("window.adaChess && window.adaChess.ready", timeout=15000)
                        checks[f"wasm as {'application/wasm' if prefix == 'wasm-a' else 'octet-stream'}"] = (
                            page.locator(".pc").count() == 32)
                checks["no console errors"] = not errs
                bad = [k for k, v in checks.items() if not v]
                failures += len(bad)
                results.append((name, f"{w}x{h}", len(checks) - len(bad), len(checks), bad, errs[:3]))
                ctx.close()
            browser.close()
    server.shutdown()
    for r in results:
        print(f"{r[0]:9} {r[1]:9} {r[2]}/{r[3]} ok" + (f"  FAIL {r[4]} {r[5]}" if r[4] else ""))
    print("WEB SMOKE OK" if failures == 0 else f"WEB SMOKE FAILED: {failures}")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
