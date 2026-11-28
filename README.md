# ada-chess

A chess engine in Plain Ada (SPARK-ready), compiled to WebAssembly, with a browser front end laid out like the classic Fritz 5 window: board on the left, two digital clocks, a move list and an engine panel on the right, and a button bar with **Auto White / Auto Black** toggles (engine vs engine by default).

- Live: https://robertboettchersf.github.io/ada-chess/
- Design: [docs/DESIGN.md](docs/DESIGN.md)
- Status: **v0.11** (feature freeze; same play as v0.10, code prepared for SPARK) — items 1–3 plus the core of the search (items 6–7): Auto players search in a Web Worker (iterative-deepening alpha-beta + quiescence + transposition table, killers + history ordering, null move, PVS and late-move reductions over the fitness) with think time from their own clock (at most 5 % of it per move, planning for at least 40 more moves and more in long games, 1 s minimum while the clock allows; endgame passed-pawn extensions; every draw scores as a draw, bad for the side ahead; mop-up, development-order, progress, passed-pawn and king-centre terms; endgames get twice the think time while over a minute is left) and a 'White/Black thinking…' overlay; `?nodes=N` gives a fixed node budget for exact seeded replays; human moves by click with a promotion picker; clocks; paper-style scoresheet (`# | White | Black`, second block from move 26, click a move to view it) with result; resignation (Auto resigns after 5 own scores ≤ −700 when the opponent can still mate; a Debug toggle gives 100 ms thinks; Resign button with confirmation for a human side); replay; all draw rules; one compact report file per side on ⏸ and at game end. Settings and weight evolution arrive in later items.

The layout is inspired by Fritz 5 (ChessBase). No ChessBase artwork, fonts or other assets are used; pieces are Unicode glyphs.

## Build and test

Native smoke and perft (GNAT 12.3 or 14 and gprbuild on the PATH; contracts on, warnings are errors):

```
./test.sh
node tools/selfplay_wasm.js 20 1 10 20000   # after ./build.sh: 20 Auto-vs-Auto games with the page's wasm,
                                            # fixed 20,000 nodes per move (= the page with ?seed=S&nodes=20000)
node tools/h2h_wasm.js new.wasm old.wasm 20 101 100000   # head-to-head of two wasm builds, fixed nodes, alternating colours
./obj/tests/bench 1000000 2000                          # native: depth and nodes/s on 8 positions (fixed nodes, fixed time)
```

WebAssembly page (needs AdaWebPack 24 at `~/toolchains/adawebpack-24`, or set `ADAWEBPACK`; the script never downloads it):

```
./build.sh
```

This writes `docs/index.html` (one self-contained file) and `docs/version.txt` with the same stamp `vMAJOR.MINOR bYYYYMMDD-HHMM <commit>` (Berlin time).

One-time toolchain install, only after agreeing to the ~150 MB download:

```
tools/get-toolchain.sh
```

Browser smoke (bot-side; Python Playwright with Chromium, Firefox and WebKit):

```
python3 tools/smoke_web.py
```

## Layout

- `src/` — Ada core (web-safe subset, see `docs/WEB_SAFE.md`): `Chess.Material` (material and phase helper), `Chess.Policy` (think time, resign and claim rules), `Chess.Fitness` (the 19-term table), `Chess.Search`, `Chess.Rules`, `Chess.Types`, `Chess.Board` (0x88 board, FEN), `Chess.Zobrist`, `Chess.Random`, `Chess.Movegen` (legal moves, make/unmake, perft), `Chess.Notation` (SAN), `Chess.Game` (clocks, run/pause, Auto, clicks, replay), `Chess.API` (integer host interface).
- `tests/` — native smoke and perft; `tests/baseline_v0.10/` the v0.10 freeze baseline (`run.sh` reruns and diffs it).
- `web/template.html` — the JavaScript host: draws and handles input only.
- `tools/` — `embed.py`, `get-toolchain.sh`, `smoke_web.py`.
- `docs/` — the published page, `version.txt`, design notes.

Press **F9** (or **Debug**) for a `poncelet-report` v1 JSON file to send back with bug reports.

## Credits

Written by an AI coding assistant (Grok Bot) working with Robert Boettcher, who sets the design and tests every step. MIT licensed (see `LICENSE`).
