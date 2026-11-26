#!/usr/bin/env python3
"""Web smoke for docs/index.html (bot-side check, needs Python Playwright
with chromium, firefox and webkit installed). Run after ./build.sh:

    python3 tools/smoke_web.py [shots-dir]

Serves the repo on 127.0.0.1, then per browser and viewport checks: no
console errors, stamp equals docs/version.txt, 32 pieces drawn matching the
FEN from Ada, no horizontal scroll, BOARD flips, a flag switches labels to
German, F9 downloads a poncelet-report v1 JSON, and the wasm loads from a
file served as application/wasm and as application/octet-stream.
Game (1280x800 and 390x844, seed 12345): Play runs several Auto moves with
the expected seeded SAN line, pause stops moves and clocks, nav replays
(view only), Play resumes; at 1280x800 also a human move by clicks.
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
VIEWPORTS = [(1280, 800), (390, 844), (320, 640)]
SEED_LINE = ["Na3", "h5", "Nb5", "Nf6", "h4", "Nc6"]   # seed 12345, same as native/wasm in node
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


def game_checks(page, checks, name, w, h):
    page.click("#navPlay")
    page.wait_for_function("adaChess.plies() >= 6", timeout=10000)
    checks["Play runs Auto moves"] = page.evaluate("adaChess.running()") == 1
    sans = page.evaluate("adaChess.sans()")
    checks["seeded SAN line"] = sans[:6] == SEED_LINE
    body = page.inner_text("#moveBody")
    checks["move list 1.Na3 h5 2.Nb5"] = body.replace("\n", " ").startswith("1.Na3 h5 2.Nb5")
    page.click("#navPlay")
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
        page.wait_for_function("adaChess.plies() >= 14", timeout=10000)
        page.click("#navPlay")
        page.screenshot(path=os.path.join(SHOTS, f"{name}-{w}x{h}-midgame.png"))
        # human plays White by clicks
        page.click("#btnNew")
        page.uncheck("#autoW")
        page.click('[data-sq="e2"]')
        tgt = page.locator('[data-sq="e4"].tgt').count() == 1
        page.click('[data-sq="e4"]')
        page.wait_for_function("adaChess.plies() >= 2", timeout=5000)
        checks["human move e2-e4 by clicks, Black replies"] = tgt and page.evaluate("adaChess.sans()[0]") == "e4"
        page.check("#autoW")
        page.click("#navPlay")
        page.click("#btnNew")


def main():
    os.makedirs(SHOTS, exist_ok=True)
    server = http.server.ThreadingHTTPServer(
        ("127.0.0.1", 0), functools.partial(Handler, directory=ROOT))
    threading.Thread(target=server.serve_forever, daemon=True).start()
    base = f"http://127.0.0.1:{server.server_port}/docs/index.html"
    version = open(os.path.join(ROOT, "docs", "version.txt")).read().strip()
    results, failures = [], 0
    with sync_playwright() as pw:
        for name in os.environ.get("BROWSERS", "chromium firefox webkit").split():
            browser = getattr(pw, name).launch()
            for (w, h) in VIEWPORTS:
                checks = {}
                ctx = browser.new_context(viewport={"width": w, "height": h},
                                          accept_downloads=True)
                page = ctx.new_page()
                errs = []
                page.on("console", lambda m: errs.append(m.text) if m.type == "error" else None)
                page.on("pageerror", lambda e: errs.append(str(e)))
                page.goto(base + "?seed=12345")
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
                    game_checks(page, checks, name, w, h)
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
