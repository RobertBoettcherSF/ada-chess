# ada-chess — design draft 0.11

Status: draft 0.3 (2026-11-26), Robert's answers folded in; items 1–3 and the core of 6–7 landed (v0.11, feature freeze). Repo: `RobertBoettcherSF/ada-chess`, **public** (GitHub Pages + githack).

## 1. Goals

1. A browser chess app in the style of the Fritz 5 window Robert sent: board left, clocks top right, move list middle right, engine panel lower right, button bar at the bottom. Layout only; no ChessBase artwork, fonts or assets are copied.
2. Two players, White and Black. Each has an **Auto** toggle (both on by default, so the default is engine vs engine). Auto off means a human moves that side by clicking.
3. Engine goal: **checkmate the other king in as few moves as possible, as fast as possible.** Search prefers the shortest mate; reports track moves-to-mate and think time.
4. Standard tournament rules (FIDE Laws of Chess). White always moves first. Default 10 minutes per player, no increment; Settings allow 1–99 minutes per player or no time limit, plus an optional increment. Flag fall is a loss (unless the opponent cannot mate: draw).
5. When a game ends, **White and Black each write a report file** that Robert uploads back to the bot for analysis and tuning.
6. Auto players are driven by an explicit, weighted **fitness function** (Robert, 2026-11-26: "Auto for both should use fitness function"). Weights **evolve on their own across games** (Robert may run several games in a row), driven by a **seed** that is visible and editable in Settings so runs can be compared. Weights and seed are logged in both reports.

## 2. ada-bot-brain rules that apply

Read from `ada-bot-brain` at `0d8cb21` (2026-11-24).

| Rule | Source | What it means here |
| --- | --- | --- |
| Item → plan → Go, one item at a time, built fully | `INSTRUCTIONS.md` (Item, plan, Go); D-010 | §11 lists items; each gets its own numbered plan and Go |
| Plain Ada core with contracts, SPARK-ready | D-001, D-014, INSTRUCTIONS Goal 1 | Rules, move gen, search, eval and clock in Ada; JS only draws and handles input/files |
| Web-safe subset in the engine core | D-001; `PRACTICES.md` (Web-safe Ada subset checklist) | No tasking, heap, handlers, `Text_IO`; fixed arrays; copy the checklist into `docs/WEB_SAFE.md` and tick it |
| Integer-only host ABI | D-004 | Moves, squares, scores, clocks passed as integers; SAN/FEN text via a byte buffer pointer + length |
| Wasm build with AdaWebPack, `-gnatp`; native `-gnata` smoke calls every unit | D-006, D-027, D-016 | `build.sh` reads `ADAWEBPACK` (default `~/toolchains/adawebpack-24`), stops if missing, never downloads |
| Runtime checks on natively; warning-free on GNAT 12.3 and 14; tests fail on warnings | D-003, D-012, D-015 | `-gnat2022 -gnata -gnatwa`, test target adds `-gnatwe` |
| Static GNAT runtime for native runners | D-002 | `perft` / `selfplay` binaries; `ldd … | grep libgnat` prints nothing |
| Single-file HTML, stamp `vX.Y bYYYYMMDD-HHMM <sha>` (Berlin time), `version.txt`, curl-verify | D-005; PRACTICES (Githack / publish) | Stamp also in every report and report file name |
| Web-app defaults | D-025 | en-GB + de/es/fr flags, soft sounds + Sound off, reduced motion, visible stamp, visible Debug button, F9 report |
| F9 report for games and engines: `poncelet-report` v1 + free `custom` | D-007, D-017, D-026 | The two game-end files use this schema (§7) |
| Games practices | `PRACTICES-games.md` | One command entry point for human and Auto; log actions (moves) not just state; Auto uses only the public API; events are data; core never imports UI; in-game confirms; map `key` and `code` |
| Wasm maths pitfalls | PRACTICES (Build and test) | Integer centipawns only; no `Elementary_Functions`, no `Float'Floor` |
| Tests lean; bug fix = failing test first | INSTRUCTIONS; PRACTICES (Build and test) | perft + small smoke set (§9) |
| Robert's laptop is the source of truth; no big downloads | INSTRUCTIONS (Robert's machine) | Scripts run from a fresh clone on Mint 21.3 / GNAT 12.3 |
| GitHub Pages `main` `/docs`, two commits per deploy, curl-verify, commit-pinned githack test link | PRACTICES (GitHub Pages publish, Githack); D-024 | Same layout as murmuration-spark / spectrum-analyzer |
| Repos private unless public needed | PRACTICES (Githack 7, GitHub Pages) | Robert chose public (2026-11-26): needs githack and Pages |
| SPARK only after design freeze; Silver first, Gold later; no Annotate/Assume; commit `proof/gnatprove.out`; Robert-run counts | D-008, D-011, D-022; PRACTICES (SPARK proofs) | Contracts now, proofs in the last items |
| Disclose AI use; English identifiers | INSTRUCTIONS | README credits; code identifiers in English |
| After onboarding: STATUS entry, `contributions/<project>.md`, ACTIONS line | `ONBOARDING.md` | Proposed to Robert, not pushed without his Go |

License: MIT (Copyright 2026 Robert Boettcher), as in murmuration-spark and spectrum-analyzer.

## 3. Repo layout (mirrors spectrum-analyzer / murmuration-spark)

```
chess.gpr            native build (static binder, -gnat2022 -gnata -gnatwa)
build.sh             wasm build → docs/index.html (one file) + docs/version.txt
prove.sh             gnatprove (later items only)
src/                 Ada core (web-safe)
tests/               smoke.adb (every unit, -gnata), perft.adb, tests.gpr
tools/               embed.py (base64 inline), get-toolchain.sh (opt-in), smoke_web.py (Playwright), selfplay/ (native runner, later)
web/template.html    JS host: draws, input, clocks' wall time, file download
docs/                index.html, version.txt, .nojekyll, DESIGN.md, WEB_SAFE.md
proof/               gnatprove.out, version.txt (later)
```

## 4. Ada core

All packages under `Chess.*`, no globals except one `Game` state record owned by `Chess.API`.

- **`Chess.Types`** — `Square` (0x88, 0..127), `Piece`, `Color`, `Move` (packed integer: from, to, promo, flags), ranged `Score` (centipawns, mate band).
- **`Chess.Board`** — 0x88 mailbox board, side to move, castling rights, en-passant square, halfmove clock, fullmove number, king squares, Zobrist key (`Interfaces.Unsigned_64`; fine on wasm32 as i64). FEN in/out. Make/unmake with a fixed-size undo stack. Invariant contract: one king per side, key matches board.
- **`Chess.Movegen`** — pseudo-legal generation into a fixed `Move_List` (max 256), legality by "own king not attacked after make". Castling through/out of check, en passant (incl. pinned EP), promotions to Q/R/B/N.
- **`Chess.Rules`** (arbiter) — game status: ongoing, checkmate, stalemate, threefold repetition, 50-move rule, fivefold / 75-move (automatic), dead position (insufficient material: K–K, K+B–K, K+N–K, K+B–K+B same colour bishops), flag fall, flag fall but opponent has no mating material (draw). History of Zobrist keys for repetition (fixed array, max game length e.g. 1024 plies). SAN generation (with disambiguation, `+`, `#`).
- **`Chess.Clock`** — two clocks in ms, increment, side-to-move; host feeds elapsed ms (`ce_clock_elapsed`), so no wall clock inside the core (web-safe checklist). Flag fall is detected in the core.
- **`Chess.Fitness`** — the weighted position fitness (§5). Pure function `Score (Board, Weights) return Centipawns`.
- **`Chess.Search`** — iterative deepening negamax alpha-beta with:
  - mate scoring `Mate − ply` so a shorter mate always scores higher, and being mated later scores better than sooner; mate-distance pruning;
  - quiescence search (captures, promotions), check extension;
  - move ordering: TT move, MVV-LVA captures, killers, history;
  - fixed-size transposition table (static array, e.g. 2^16 entries ≈ 1 MiB) with mate scores stored ply-adjusted;
  - **stepwise thinking**: no tasking in wasm, so the host calls `ce_think_step (node_budget)` each animation frame; the search keeps its own explicit stack state, or (simpler, chosen for v1) each step runs one complete depth iteration bounded by nodes and the host stops between iterations when time is up. Open detail in the search item's plan.
  - fixed-nodes mode for reproducible tests and replays (time-based search is not reproducible).
- **`Chess.Time_Manager`** (Robert: think longer when stakes are high, shorter the less clock is left; flagging is a loss):
  - base budget = remaining / max(20, est. moves left) + ¾ increment;
  - × criticality factor 0.5–3.0, raised when the best move changes between iterations, the score drops, the side is in check, a mate is in sight for either side, or there are few legal replies; lowered for a single legal move (play instantly) or a quiet, stable position;
  - hard cap = a fraction of remaining that shrinks as the clock drops (e.g. ≤ 1/5 above 3 min, ≤ 1/10 under 1 min, ≤ 1/20 under 10 s), minus a safety reserve (≥ 300 ms for host latency) so the engine never flags;
  - stops early when a forced mate is found and proven;
  - no time limit: depth/node cap from Settings instead; the clocks count up for the record.
- **`Chess.API`** — the integer host ABI (D-004), e.g. `ce_new_game(base_ms, inc_ms, seed)`, `ce_set_weight(side, idx, value)`, `ce_piece_at(sq)`, `ce_legal_count`, `ce_legal_move(i)`, `ce_play(move)` (the single command entry point for human and Auto), `ce_think_begin(budget_ms)`, `ce_think_step(nodes)`, `ce_best_move`, `ce_eval`, `ce_depth`, `ce_nodes`, `ce_pv(i)`, `ce_status`, `ce_clock(side)`, `ce_hash_hi/lo`, `ce_text_ptr/len` (SAN line, FEN bytes).

Native runners (not the core, may use `Text_IO`): `perft`, `selfplay` (engine vs engine batches, writes the same report JSON), later optional UCI.

## 5. Fitness function (Auto players)

Each Auto side has its own weight vector `W` (integers, edited in Settings, default identical for both). Two levels:

**5.1 Position fitness** (used by search at leaf nodes, from the side to move's view, centipawns):

| # | Term | Default weight | Purpose |
| --- | --- | --- | --- |
| 1 | Material (P/N/B/R/Q values) | 100/320/330/500/900 | base strength |
| 2 | Piece-square tables (middlegame/endgame blend) | 1 (scale) | development, centralisation |
| 3 | Mobility (legal-ish moves) | 4 per move | activity |
| 4 | Enemy king confinement (squares the enemy king can reach) | 12 per square removed | drives toward mate |
| 5 | Attackers near enemy king (zone hits) | 10 per hit | mating attack |
| 6 | Own king safety (pawn shield, open files) | 15 | avoid being mated |
| 7 | Enemy king to edge/corner (endgame) | 10 | mating technique K+Q/K+R |
| 8 | King distance (own king close to enemy king, endgame) | 4 | mating technique |
| 9 | Passed pawns by rank | 10–80 | convert to queen |
| 10 | Checks available | 6 | initiative |
| 11 | Draw aversion (repetition / 50-move near) | −50 | play for the win, not a draw |

Mate scores sit outside this scale: `Mate − ply` always beats any fitness value, so "fewest moves" is exact, not weighted.

**5.2 Game fitness** (computed at game end, written in the report, used for tuning):

```
F = R_result                      (win +1000, draw 0, loss −1000)
  − a × moves_to_mate              (winner only, default a = 10)
  − b × think_seconds_used         (default b = 1)
  + c × material_margin_at_end     (draw/timeout tie-break, default c = 0.1)
```

`a` and `b` express "as few moves as possible, as fast as possible" and are themselves settings.

**5.3 Evolution across games** (Robert, 2026-11-26: weights evolve on their own; he still uploads the files).

- Champion vs challenger: the page keeps a *champion* `W` and a *challenger* `W'` = champion mutated (each weight × random factor in ±10 %, a few terms per generation, integers, clamped to ranged subtypes).
- After each game: the side with the higher game fitness `F` becomes champion (ties keep the champion); a fresh challenger is mutated from it. Colours alternate each game so neither weight set always has White's first-move edge.
- All randomness (mutation, opening tie-breaks) comes from one **master seed** + game number through a small deterministic PRNG in Ada (no `Math.random`). Same seed + same settings + fixed-nodes mode ⇒ same games, so runs can be compared.
- Generation number, champion and challenger `W`, and lineage are kept in `localStorage`; Settings has *Evolve weights* (on by default), *Reset weights to defaults*, and the seed field.
- Both reports record seed, game number, generation, the `W` each side used and its parent, so the bot can rebuild the lineage from uploaded files. The native `selfplay` tool (item 9) runs the same evolution in batches.

## 6. Front end (JS host, single HTML file)

Layout mapped from the screenshot (desktop ≥ 900 px; on phone 390×844 and 320 px the panels stack under the board):

| Area | Content |
| --- | --- |
| Left | Board (Unicode or own SVG pieces), coordinates, last-move highlight, legal-move dots for a human side. Below: `|<  <  ▶  >  >|` (start, back, play/pause Auto, forward, end) and a status box (side to move, check, result text). |
| Top right | Two digital clocks `White mm:ss` / `Black mm:ss`, side-to-move indicator, flag marker. |
| Middle right | Move list: header `White – Black`, level (time control, e.g. `10 min`), date; moves in SAN with eval and depth per Auto move; click a move to view that position. |
| Lower right | Engine panel for the side thinking: engine name + stamp, eval, best move `Nf3 (3 of 28)`, depth, nodes, time used. |
| Bottom bar | `EXIT`, `NEW`, `BOARD` (flip), `SETTINGS`, Debug, Sound off, language flags, and the Auto area (plain Fritz grey; the pink in Robert's screenshot only blanked that area): **Auto White ☑**, **Auto Black ☑** (both on by default). |

- EXIT: in-game confirm (not `window.confirm`), ends the game as a resignation/abort and writes the two reports. NEW: confirm if a game is running.
- Promotion: in-game picker. Draw claims for a human side: a Claim draw button appears when threefold or 50-move applies. Auto sides claim automatically.
- Toggling Auto mid-game is allowed; it is logged in the action log.
- Keyboard: arrows for navigation, space for play/pause, F9 report; map `key` and `code`.
- Stamp visible in the footer; page polls `version.txt` from the raw origin and shows a reload banner if stale.
- Wasm instantiated from fetched bytes so `application/octet-stream` works.

## 7. Settings

Time per player 1–99 min (default 10) or *No time limit*; increment optional (default off, 0–60 s); Auto White / Auto Black (default on); engine cap (max depth / max nodes, default unlimited, used when no time limit); fixed-nodes mode (off); **seed**: shown, editable, with a *New seed* button (game number shown next to it); Evolve weights (on), Reset weights; current champion/challenger weights + `a`, `b`, `c` (viewable, editable); candidates logged per move (default 5); board orientation, sound, language. Stored in `localStorage`; one button restores defaults (keeps the seed unless changed).

## 8. Game-end report files

At game end (mate, stalemate, draw rule, flag fall, resignation/EXIT) the page downloads **two files**, one per side (Robert: fine, White and Black differ). They are for the bot, not for humans: **minified JSON, short keys, no Markdown copy.**

`ada-chess-w-v0.2-b20261126-1200-abc1234-s42-g3.json` (`w`/`b`, stamp, seed, game number)

Top level is `poncelet-report` v1 (D-007) with the required fields: schema, stamp, seeds, `test_key`, action log (the SAN move line), state hash (final Zobrist), events, errors with file/line, environment (`expected` is only required for manual F9 reports). Project fields go in `custom` (D-017), e.g.:

```json
"custom":{"side":"w","res":"1-0","why":"mate","mtm":23,"tc":[600000,0],"left":412300,
"seed":42,"g":3,"gen":7,"W":[100,320,330,500,900,1,4,12,10,15,10,4,10,6,-50],"Wp":[...],"F":583,
"san":"1.d4 d5 2.c4 dxc4 3.e4 ...",
"th":[[2100,9,412,30,"d4 30|e4 28<|Nf3 22<|c4 20<|g3 5<"],...]}
```

- `san`: the whole game in short algebraic notation, as in the Fritz move list (`1.d4 d5 2.c4 dxc4`), both sides, so either file replays the game alone.
- `th`: one entry per move this side made: `[think ms, depth, kilonodes, eval cp, candidates]`. Candidates are the top N root moves (default 5) with scores from the last completed iteration; `<` marks an upper bound (alpha-beta only proves the best move's score exactly). Mate scores as `#5` / `#-3`.
- Book-free opening, so every move has a `th` entry; a forced single legal move has `ms` ≈ 0 and one candidate.
- Rough size: ~40 bytes per move ⇒ a 60-move game ≈ 3 KB per file.

## 9. Testing (lean)

- **perft** (native, `tests/perft.adb`): start position depth 1–4 (20 / 400 / 8 902 / 197 281), Kiwipete depth 1–3 (48 / 2 039 / 97 862), and the standard positions 3, 4 and 5 to depth 3. Depth 5–6 as an optional slower run.
- **smoke** (native `-gnata`, calls every unit once, D-027): mate-in-1 and mate-in-2 found with the shortest mate; stalemate; threefold; 50-move; dead position; flag fall vs lone king = draw; castling and EP legality; FEN round trip; make/unmake restores the Zobrist key.
- **web smoke** (`tools/smoke_web.py`, Python Playwright): page loads with no console errors, stamp equals `version.txt`, one Auto game at fixed nodes reaches a result, both report files produced; same seed twice ⇒ identical `san` line; 390×844 and 320 px; Chromium, Firefox, WebKit; both wasm MIME labels.
- Bug fixes: failing test first, then the fix.

## 10. Publishing

Public repo `ada-chess` (Robert, 2026-11-26), GitHub Pages from `main` `/docs`, one self-contained `docs/index.html`. Each deploy is two commits (sources, then built page). Curl-verify the live URL and `version.txt` from `raw.githubusercontent.com`; send Robert the commit-pinned `rawcdn.githack.com` link (D-024). Local zip is a fallback for proof runs.

## 11. Implementation items (each gets its own plan and Go)

1. **Skeleton and shell page** — repo, MIT LICENSE, README, `chess.gpr`, `build.sh`, `tests.gpr`, `Chess.Types` + `Chess.Board` (start position, FEN in/out), integer API to read squares; static Fritz-style layout with board drawn from Ada, empty panels, stamp + `version.txt`, Debug/F9 skeleton, flags, Sound off, reduced motion; Pages `/docs` live and curl-verified.
2. **Move generation and a playable shell** (revised by Robert, Go 2026-11-26; landed as v0.2) — Auto area turned plain grey; `Chess.Movegen` (pseudo-legal + legality, castling, en passant, promotion), make/unmake, Zobrist keys, native `perft` runner; `Chess.Game` in Ada: ▶/⏸ starts and pauses, Auto sides play a seeded random legal move every 0.5 s (placeholder until fitness + search), a human side moves by click piece → click target (legal targets highlighted, promotion to queen), clocks count down, flag fall loses, SAN move list (`1.d4 d5 2.c4 dxc4`, `+`, `#`), `|< < > >|` replay (view only, pauses), game stops at checkmate or stalemate.
3. **Draw rules, fitness v1 and per-side files** (Go 2026-11-26; landed as v0.3, see §15) — threefold / 50-move (claimable; Auto claims), fivefold / 75-move / dead position automatic, flag fall against a side that cannot mate = draw, stalemate; promotion picker; `Chess.Fitness` v1 with seeded per-side jitter; Auto plays the best 1-ply fitness move (mate in one always); compact per-side `poncelet-report` v1 files on ⏸ and at game end. This pulls the fitness part of item 5 and the per-side files of item 8 forward.
4. **Settings** — Settings dialog (1–99 min or no limit, optional increment, Auto toggles, seed shown/editable + New seed), NEW / EXIT confirms, localStorage.
5. **Fitness tuning** — per-side weights in Settings; eval shown in the status box (v1 terms and defaults landed in v0.3).
6. **Search** — iterative deepening alpha-beta, quiescence, mate-distance scoring, TT, move ordering, stepwise thinking; mate-in-N smoke; engine panel live (eval, best move `x (1 of n)`, depth, nodes, time). *Core landed in v0.4 (§16): stepwise iterative deepening alpha-beta, quiescence, mate-distance scores, killer moves; TT and the search worker in v0.5 (§17); history heuristic, null move, PVS and late-move reductions in v0.6 (§18); still to come: aspiration windows, finer time control.*
7. **Auto players and time management** — Auto White/Black on by default, engine vs engine full games under the clock, play/pause button, `Chess.Time_Manager` (criticality factor, shrinking cap, safety reserve), early stop on proven mate. *A simple clock-aware node budget landed in v0.4 (§16).*
8. **Evolution** — champion/challenger evolution of the weights across games with seeded PRNG (the per-side files landed in v0.3).
9. **Self-play runner** — native `selfplay` batch (a first version without evolution landed in v0.3: `obj/tests/selfplay [games] [first_seed] [v]`) running the same seeded evolution and writing the same reports; a summary table across games.
10. **Polish** — phone/320 px layout, full de/es/fr strings, sounds (move, capture, check, flag), three-browser smoke.
11. **Optional UCI front end** for the native binary (play against other engines / GUIs), only if Robert wants it.
12. **Design freeze → SPARK Silver** (AoRTE) on the core; `proof/gnatprove.out`, badge, Robert-run pending.
13. **SPARK Gold** on key properties (board invariants, make/unmake restores state, generated moves are legal), later.

## 12. Open questions for Robert

Draft 0.1 questions 1–5 are answered (folded into §1, §4, §5.3, §7, §8). None open now; new ones go to the plan of the item that raises them.

## 13. Item 1 plan — skeleton and shell page (Go 2026-11-26; landed, deviations at the end)

1. **Repo** `RobertBoettcherSF/ada-chess`, public, created from the local tree with `gh repo create --public --source=. --push` (not an empty repo first); description "Chess engine in Plain Ada, compiled to WebAssembly, Fritz-style browser UI". Files: `README.md` (what it is, build/test commands matching the scripts, AI-use disclosure, "layout inspired by Fritz 5; no ChessBase assets"), `LICENSE` (MIT, 2026 Robert Boettcher), `.gitignore` (`obj/`, `*.wasm` outside `docs/`).
2. **Ada core (web-safe, contracts on)**:
   - `src/chess.ads` (root package, version constant `0.1`);
   - `src/chess-types.ads`: `Color`, `Piece_Kind`, `Piece` (incl. `Empty`), `Square` (0x88, `0 .. 127`) with `Is_On_Board`, `File_Of` / `Rank_Of`, ranged `Centipawns`;
   - `src/chess-board.ads/.adb`: `Position` record (0x88 array, side to move, castling rights, en-passant square, halfmove clock, fullmove number, king squares); `Start_Position`; `Set_FEN` (returns a status code, no exceptions) and `Get_FEN` into a fixed buffer; `Piece_At`; invariant function `Is_Valid` (one king per side, no pawns on ranks 1/8) used as `Post` on `Set_FEN` success and `Start_Position`; `Board_Hash` (FNV-1a of the FEN, a stand-in until Zobrist in item 2, labelled as such);
   - `src/chess-api.ads/.adb`: integer exports `ce_init`, `ce_piece_at(sq)`, `ce_side_to_move`, `ce_fen_ptr` / `ce_fen_len`, `ce_hash_hi` / `ce_hash_lo`, `ce_version`; a last-chance handler export that records file/line codes for the F9 report (`ce_error_*`).
3. **Builds**:
   - `chess.gpr`: native, `-gnat2022 -gnata -gnatwa`, binder `-static` (D-002);
   - `tests/tests.gpr` + `tests/smoke.adb`: adds `-gnatwe`; calls every unit once: start position FEN equals the standard FEN, FEN round trip on 3 positions (start, Kiwipete, an en-passant position), `Is_Valid` true, a bad FEN returns an error code, `Board_Hash` stable; prints `SMOKE OK <stamp>`;
   - `test.sh`: one command, builds and runs the smoke on GNAT 12.3 from a fresh clone;
   - `build.sh`: reads `ADAWEBPACK` (default `~/toolchains/adawebpack-24`), stops with a clear message if missing, never downloads (D-016); compiles `src/` with `llvm-gcc --target=wasm32 -O2 -gnat2022 -gnatwa -gnatp` (D-006, D-027), `wasm-ld` with one `--export=` per ABI name; computes stamp `v0.1 bYYYYMMDD-HHMM <short-sha>` in Europe/Berlin (trailing `+` if dirty); runs `tools/embed.py` → `docs/index.html` (single file, base64 wasm) and `docs/version.txt`;
   - `tools/get-toolchain.sh`: opt-in copy of the PRACTICES recipe, run only with Robert's agreement; `tools/embed.py`.
4. **Page** (`web/template.html` → `docs/index.html`), desktop layout following the screenshot:
   - left: board with the start position read square by square from Ada (Unicode pieces, coordinates a–h / 1–8), below it the nav buttons `|< < ▶ > >|` (shown, disabled until item 3) and the status box "White to move" plus the FEN from Ada;
   - top right: clocks `10:00` / `10:00`, side-to-move dot on White (static until item 4);
   - middle right: move list panel with header `White – Black`, level `10 min`, today's date, empty move area;
   - lower right: engine panel `ada-chess v0.1`, eval `—`, best move `—`, time `—`;
   - bottom bar: `EXIT`, `NEW` (reset to start position), `BOARD` (flips the board, works now), the pink area with **Auto White ☑ / Auto Black ☑** (checked by default, remembered in `localStorage`, labelled "engine arrives in item 7"), Debug button, Sound off toggle, flags en-GB / de / es / fr switching every label;
   - footer: visible stamp; polls `version.txt` from `raw.githubusercontent.com` (`no-store`) and shows a reload banner with the commit-pinned githack link if it differs;
   - F9 / Debug: in-page dialog asks "what did you expect?", then downloads a `poncelet-report` v1 JSON (stamp, seed `0` placeholder, empty action log, board hash, FEN, events, errors incl. Ada last-chance file/line and `window.onerror`, environment); opening it pauses nothing yet (no game);
   - soft click sound on button press (Web Audio unlocked on first tap), off by Sound off; no animations under `prefers-reduced-motion`;
   - phone 390×844 and 320 px: panels stack under the board, no horizontal scroll;
   - wasm instantiated from fetched/inlined bytes (works as `application/octet-stream`).
5. **Docs**: `docs/DESIGN.md` (this file), `docs/WEB_SAFE.md` (PRACTICES checklist copied and ticked for item 1), `docs/.nojekyll`.
6. **Verification before announcing**:
   - `./test.sh` passes warning-free (GNAT 12.3 on the box; GNAT 14 compile check if present);
   - `./build.sh` produces one `docs/index.html` + `docs/version.txt` with the same stamp;
   - `tools/smoke_wasm.mjs` (Playwright) in Chromium, Firefox and WebKit at 1280×800, 390×844 and 320 px: no console errors, stamp equals `version.txt`, 32 pieces drawn and matching the FEN from Ada, BOARD flips, a flag switches labels to German, F9 produces valid JSON with the required fields, wasm loads when served as `application/wasm` and as `application/octet-stream`; screenshots kept for obvious-breakage checks only;
   - publish: Pages from `main` `/docs` via `gh api … pages` (object-form `source`); two commits (sources, then built page); curl the live URL for the stamp, curl `version.txt` from `raw.githubusercontent.com`; check the commit-pinned `rawcdn.githack.com/RobertBoettcherSF/ada-chess/<commit>/docs/index.html`.
7. **Report to Robert** (D-024): live URL, commit-pinned githack link, stamp, smoke results; how to run `./test.sh` (and `./build.sh` if his toolchain is installed) on his laptop. Then propose (not push) the ada-bot-brain STATUS entry, `contributions/ada-chess.md` and ACTIONS line for his Go.

Not in item 1: move generation, rules, clocks running, Settings dialog, engine, reports.

**Deviations when item 1 landed (2026-11-26):**

- Web smoke is `tools/smoke_web.py` (Python Playwright, already on the build box) instead of `tools/smoke_wasm.mjs`.
- No `ce_error_*` exports: the AdaWebPack runtime's last-chance handler already calls the host import `__gnat_put_exception (message, length, line)`; the page records it in the F9 `errors` list. With `-gnatp` the current core imports nothing.
- The wasm loader takes a `?wasm=<url>` test parameter so the smoke can check `application/wasm` and `application/octet-stream`; the page itself uses the inlined bytes.
- EXIT asks for an in-game confirm, then ends the session (board back to start, dimmed, status says press NEW); a browser tab cannot close itself.

## 14. Item 2 as landed (v0.2, 2026-11-26)

- Ada units: `Chess.Zobrist` (keys as pure splitmix64 functions, no tables to elaborate), `Chess.Random` (seeded splitmix64, state passed in), `Chess.Movegen`, `Chess.Notation` (SAN), `Chess.Game` (positions, history, clocks, run/pause, Auto, clicks, replay view), `Chess.API` (integer exports, see `src/chess-api.ads`).
- JS forwards elapsed time (`ce_tick` every 50 ms), clicks (`ce_click`), buttons (`ce_toggle_run`, `ce_nav`, `ce_set_auto`, `ce_new_game`) and only draws.
- Seed: random per NEW, or `?seed=N` in the URL; shown in the status box and written to the F9 report (`seeds.master`), whose `replay.actions` is the SAN list.
- Until item 3, a game also stops at 1,024 plies (shown as "move limit reached").
- Deviations: none in behaviour. The engine panel shows the last move with "(random)" instead of a rank like "(1 of 6)"; no rank exists until search (item 6).

## 15. Item 3 as landed (v0.3, 2026-11-26)

- New Ada units: `Chess.Rules` (insufficient material, "can this side still mate"), `Chess.Fitness` (terms, default weights, seeded jitter, weight hash, `Evaluate`). `Chess.Game` rewritten: per-ply info (think ms, Auto, legal count, score, top 3 candidates with SAN + score, term breakdown), Zobrist key history for repetitions, claims, promotion pending → `Promote`.
- Fitness v1 terms (order = ABI and file order): material, pawn advance, pawn capture (bonus even when recaptured — the pawn-honour rule), centre pawns d/e and knight development in the first 4 own moves, king pressure (attacks near the enemy king), king confinement (fewer enemy king moves), check, hinder mobility (fewer enemy replies), hinder development (enemy minors still at home), hanging (worst loss of a non-pawn piece; pawns exempt), promotion, mate, draw (avoid a draw when ahead or level, seek it when behind). Weights are integers in hundredths of a centipawn per unit; defaults in `Chess.Fitness.Default_Weights`. Each side gets ±5 % seeded jitter (mate excluded) so White and Black differ; weights and their 64-bit hash are in F9 and the per-side files.
- Auto: scores every legal move after making it (1 ply), always plays a mate in one, ties broken by the game's seeded RNG; engine panel shows `7...Nxb5 (1 of 6)`, `fitness <score>` and the top 3 candidates.
- Draw rules: stalemate; threefold and 50-move claimable (Claim draw button for a human side to move; Auto claims at its turn); fivefold, 75-move and dead position end the game automatically; flag fall is a draw when the opponent has no mating material. Repetition uses the Zobrist key history since the last irreversible move; the en-passant key counts only when an enemy pawn stands beside the pushed pawn (pins ignored).
- Result `1-0` / `0-1` / `½-½` + reason in the status box and at the end of the move list. The 1,024-ply cap is gone; a 12,000-ply safety stop remains (unreachable in practice: the 75-move rule and fivefold end games first).
- Per-side files: on ⏸ and at game end White and Black each download `ada-chess-w|b-v0.3-s<seed>-p<plies>.json`, compact JSON with the poncelet-report v1 fields; `custom` holds side, result, reason, clock left, weights + hash, term keys and one row per own move `[ply, think_ms, n_legal, san, score, "san score|…", terms]` (human moves: first four fields). About 1 KB per 3 own moves.
- Deviations: think time is the clock time used for the move, which includes the 0.5 s Auto pacing (there is no search yet). The "hanging" term is a static exchange approximation (attacker count + cheapest attacker), not a full SEE. No resign (deferred). The browser may ask once to allow multiple downloads at game end. 1-ply play has a clear first-move edge (50 native games: 34 White wins, 5 Black, 11 draws; average 76 plies).

## 16. v0.4 as landed (search, 2026-11-26)

- New `Chess.Search`: negamax alpha-beta with iterative deepening from depth 2, quiescence on captures and promotions (all evasions when in check, ply cap 40), mate scores `1,000,000 − ply` (shorter mates first), killer moves, MVV-LVA ordering, root moves re-ordered by the previous iteration. A repetition inside the search (or of a game position) is scored as a draw through the fitness Draw term. Mate in one is still found and played before any search.
- Leaf value for the side to move = move bonuses earlier on the path (pawn capture, check, promotion — signed by side) − fitness of the last move. The opening terms (centre pawns, knight development), king pressure and development are now counted for both sides (ours − theirs) so scores mean the same at every depth; this changes 1-ply values compared with v0.3.
- Stepwise: the root is searched one root move at a time, at most ~40 ms of work per 50 ms host tick, so the page and the clocks stay live while the engine thinks. A root move at depth 3+ that needs more than 60,000 nodes (or the think more than twice its budget) abandons that iteration and the last completed one is used. Every decision depends on node counts only, so native, Node and browser runs pick the same moves for the same seed and clock buckets.
- Budget (nodes): clock left minus a 10 s reserve, rounded down to 10 s, / 40 moves; ×2 when in check or after a capture (critical), ½ in the first 4 moves; capped at 1/8 of the usable clock and 30 s; × 200 nodes per ms. The next depth starts only if the predicted cost (3× the last iteration) fits. Inside the reserve the engine stops at depth 2. Emergency stop when the clock falls below 5 s during a think. The 0.5 s minimum per Auto move stays.
- Ranking: root moves are searched with a window that keeps exact scores for anything that can still be in the top 3 (ties included); ties at the top are broken by the seeded RNG. Each candidate stores its expected best reply.
- Per-side files: rows of own Auto moves are now `[ply, think_ms, n_legal, san, score, depth, nodes, "san>reply score|…", terms]` (human moves keep 4 fields). `terms` is still the breakdown right after the move (1 ply), not of the search leaf.
- Engine panel: while thinking, the current best `N.SAN (1 of n)`, score, completed depth, nodes, expected reply; after the move the same for the move played plus the top 3 `san>reply score`.
- Tests: native smoke has Robert's v0.3 game positions (no 5.Ne5, no 8...e3) and checks depth ≥ 3 with three ranked candidates and replies; `tools/selfplay_wasm.js` runs self-play with the page's own WebAssembly in Node; `build.sh` now fails if the wasm has any import other than the runtime's last-chance handler (a missing unit would otherwise link silently as an import).
- Deviations: no transposition table yet; the 60,000-node per-root-move cap (to keep ticks short) usually stops the search at depth 5–6 on a desktop, well before the clock budget, so the engine uses roughly 1 minute of a 10-minute clock per game; deeper thinking needs a resumable (non-recursive) search or a worker, planned with item 7.

## 17. v0.5 as landed (worker + TT, 2026-11-26)

- **Web Worker.** The page starts a second instance of the same wasm in a Web Worker (from a Blob, so the page stays one file). When an Auto side has to move, the game (main instance) prepares the search (mate-in-one check) and reports `ce_think_pending`; the page sends the worker the seed, the move list (`ce_move_code`), the node budget and the planned time (`ce_think_budget`, `ce_think_target_ms`). The worker replays the game with `ce_play_code`, searches in steps of 20,000 nodes, posts progress (completed depth, nodes, best move, expected reply, score) and finally the root results (score, exact flag, reply per legal move). The page installs them with `ce_sr_set` / `ce_sr_finish`; the game then breaks ties with its seeded RNG and plays after the 0.5 s minimum. Pause, NEW, nav or toggling Auto cancel the job; on resume the think restarts from the current clock. Without a worker (e.g. blocked), the v0.4 on-page stepping is used.
- **Time.** In the worker there is no per-root-move cap. From the measured nodes/ms the worker turns the planned time into the search's node budget (next depth starts only if it fits) and twice the planned time into a hard node limit (stops inside a root move; the last completed depth is used). Planned time is unchanged from v0.4 except the cap: (clock − 10 s reserve, rounded to 10 s) / 40, ×2 critical, ½ in the first 4 moves, ≤ 1/8 of the usable clock, ≤ 60 s. So a think never reaches the reserve; if the clock still falls under 5 s while waiting, the game answers at depth 2 itself.
- **Reproducibility.** A time deadline depends on the machine, so in the default mode the same seed does not replay the same game. `?nodes=N` switches to a fixed node budget per move (worker or not): the same seed then gives the same game in the browser, in Node (`node tools/selfplay_wasm.js 1 <seed> 10 <N>`) and natively — unless a side gets into the 10 s reserve, where the search stops at depth 2.
- **Transposition table** in `Chess.Search`: 65,536 entries (key, depth, bound, score, best move), always-replace-if-not-deeper, cleared at every think (so a think does not depend on earlier ones), mate scores stored relative to the node. Cutoffs in the main search (not quiescence); the stored move is searched first. Smoke: at fixed depth the TT gives the same best score and an equally good best move as without it on 5 positions, with 7–51 % fewer nodes.
- **Overlay** "White thinking… depth N" / "Black thinking…" (en/de/es/fr) on the board while a side searches and the clock runs.
- **Per-side files** add `tot_ms` (sum of think ms of the side's moves), `max_d` (deepest completed search) and `mode` (`worker-time`, `worker-nodes-N`, `page`, `page-nodes-N`).
- Deviations: the hard stop is a node limit computed from the measured speed, so it can overshoot or undershoot the time slightly; the worker replays the whole game for every think (cheap, keeps one source of truth); repetition draws found in the search can be stored in the TT (path dependence, accepted); no new fitness terms or weight changes (Robert's v0.4 rook shuffle with tied scores is not addressed directly — deeper search and repetition-as-draw help, ties are still broken by the RNG).

## 18. v0.6 as landed (scoresheet + faster search, 2026-11-26)

(Robert's Go asked for "§17 v0.6"; §17 already holds v0.5, so v0.6 is §18.)

- **Scoresheet move list.** The move panel is a paper-style grid: header `# | White | Black` (localised column names), one row per move number. Moves 1–25 fill the left block; from move 26 a second block with its own header stands beside it (rows 26–50); beyond 50 the next pair of blocks (51–75 | 76–100) follows below, and so on. Headers are sticky, the panel scrolls on its own (it has no intrinsic height, so the page never grows), the current move is highlighted and kept in view, and the result is shown under the blocks. Clicking a move shows that position (new export `ce_nav_to`, `Chess.Game.Navigate_To`, same pause rule as the nav buttons); the nav buttons work as before.
- **Header** `Limit: 10 min` (en; de `Limit`, es `Límite`, fr `Limite`); `limitText` also gives `Limit: 10+5` for an increment and `Limit: none` without a clock (neither exists yet, the page has a fixed 10-minute clock and no increment).
- **Board coordinates** a–h / 1–8 inside the edge squares: bold, about a quarter of a square (min 11 px), dark brown on light squares, cream with a soft shadow on dark squares.
- **Search speed-ups** (`Chess.Search`; no new fitness terms, no weight changes):
  - *History heuristic*: per side, from-square × to-square table; a quiet move that causes a cutoff adds depth²; saturates at 3,999 (below the killer keys 4,000 / 5,000), halved after every iteration, cleared at every think. Quiet moves are ordered by it after the TT move, captures (MVV-LVA) and the two killers.
  - *Null-move pruning*: depth ≥ 3, not in check, not right after a null move, β not a mate score, the side to move has a piece other than king and pawns (zugzwang guard), and the static leaf value ≥ β. Reduction R = 2 (3 from depth 7); the null move flips the side, clears en passant, keeps the Zobrist key in step and resets the halfmove counter (no repetition across a null move); a fail-high returns β (never a mate score) and is not stored in the TT.
  - *PVS*: in inner nodes every move after the first is searched with a null window first and re-searched with the full window only if it lands inside (α, β). The root keeps its v0.4 window (exact scores for anything that can reach the top three), so candidates and replies are unchanged in kind.
  - *Late-move reductions*: depth ≥ 3, from the 4th move on, quiet, not the TT move or a killer, mover not in check and the move not giving check: one ply less with a null window; re-searched at full depth if it beats α.
  - `Start (…, Pruning => False)` turns null move, PVS and LMR off (used by the smoke comparisons).
- **Correctness checks (native smoke, 68 checks; perft 11/11).** TT vs no-TT at fixed depth (pruning off) still the same on 5 positions. Pruning vs full width at fixed depth +1: the same best move on 4 positions; on the quiet Italian middlegame the score differs by 2 (−15 full width vs −13), accepted by the check (best move among the full-width ties, or score within 5); 12–57 % fewer nodes. Mate in 2 with rook vs bare king: score `Mate_Value − 3` with and without pruning, same move. Robert's v0.3 positions still give 5.d5 (not Ne5) and 8…Nd5 (not e3).
- **Measured** (native `tests/bench.adb`, 8 positions, same binary flags for both versions): at 1,000,000 nodes per search the mean completed depth went from 6.6 to 7.9 (median 6.5 → 8); in 2 s per position from 5.9 to 7.0 (median 5.5 → 6.5); nodes/s unchanged within noise (175k vs 170k native -O1 with contracts). In the browser (Chromium, time mode, 10-minute game, seed 31337, first 300 s): v0.5 median depth 7 (6–8), 9.05 s median think, 24 plies; v0.6 median depth 8 (7–9), 8.7 s median think, 29 plies; opening move at depth 9 instead of 7. Head-to-head (`tools/h2h_wasm.js`, both builds in WebAssembly with the worker-style API, 100,000 nodes per move, 20 games with alternating colours, seeds 101–120): v0.6 13.5 – v0.5 6.5 (+13 −6 =1); median depth per move 6 vs 5 at the same nodes/s.
- **Smoke changes.** The seeded line for `?seed=12345&nodes=20000` is now 1.d4 Nf6 2.e3 d5 3.Nf3 Qd6; the full fixed-nodes game is seed 6 (1-0 in 87 plies). The web smoke checks the scoresheet header and cells, the `Limit: 10 min` header, the second block from move 26, and that a click and the nav buttons move the highlight.
- Deviations: the section number (above); no increment or "no clock" mode exists yet, so only `Limit: 10 min` is ever shown; the null-move condition uses the fitness leaf value as static eval (it includes the move-context terms, which is what the search scores); a quiet middlegame at fixed depth can choose a different move scored within a few points of the full-width choice; in time mode one 300 s browser sample had a 52 s think (critical move; the node-based hard stop overshoots when the node rate drops late in a think) — still well inside the clock and the 10 s reserve.

## 19. v0.7 as landed (resignation, 2026-11-28)

Context: in Robert's v0.6 game (seed 84026142) White passed +500 at ply 77 and Black played on for 20+ moves until 63.Qd5#. Engine search and fitness weights are unchanged.

- **Auto resigns** (`Chess.Game`): every Auto search score of the chosen move goes into a per-side window of the last 5 own scores; `Bad_Run (Side)` counts own Auto searches in a row with score ≤ −700 centipawns (`Resign_Score`; mate scores against are ≈ −1,000,000, so they count). When the 5th one in a row comes in (`Resign_Moves`), the toggle is on and the opponent can still mate on material (`Chess.Rules.Can_Mate`: not a bare king, not a lone minor against a bare king), the side resigns **instead of playing that move**: status `White_Resigns` / `Black_Resigns` (new `Status_Kind` values 13 / 14 after `Ply_Limit`, so older codes keep their numbers), result 0-1 / 1-0, the clock stops. A human move resets that side's run. The rule runs in Ada in both search modes (worker and on-page), so `?nodes=N` games stay reproducible.
- **Human resignation**: `Human_Resign_Side` is the only human side, or the side to move when both are human, or none (game over, or both Auto). The **Resign** button next to *Claim draw* is enabled only then and opens a confirmation dialog ("Resign this game for White?" / "Diese Partie für Weiß aufgeben?" / "¿Abandonar esta partida con las Blancas?" / "Abandonner cette partie pour les Blancs ?"); *Cancel* or Esc keeps playing.
- **Auto resigns toggle** in the bottom bar after Auto White / Auto Black, on by default, stored in the browser like the Auto flags and sent to Ada after every NEW (`ce_set_auto_resign`; `New_Game` turns it on).
- **Result display**: status line `1-0 Black resigns`; on the scoresheet the result is a row under the last move, as on paper: `Black resigns 1-0` (other endings show the score only, e.g. `1-0`).
- **Game files**: `custom.why` is `white_resigns` / `black_resigns`; a resigned game adds `custom.resign = {side, by: "auto"|"human", scores: [last 5 own search scores, oldest first] (empty for a human), rule, auto_resign_on}`. The F9 report has the same through its side-file copies.
- **Exports** (integers only): `ce_set_auto_resign`, `ce_auto_resign`, `ce_resign_side`, `ce_resign`, `ce_resign_count`, `ce_resign_score`, `ce_resign_auto`.
- **Smoke.** Native (77 checks, perft 11/11): Auto Black a queen and a rook down (`k7/ppp5/8/8/8/8/5PPP/3QR1K1 b`, White's rook walks up the e-file so nothing repeats) resigns on its 5th search after 4 moves (scores −1575 … −1571); with the toggle off it plays on; `Should_Resign` is false against a bare king and against a lone knight and true with a rook on the board for the same run; human resign side rules. Web (Chromium 1280x800, 28/28): toggle on by default and switching the Ada flag, Resign + confirm (Cancel keeps playing, Resign gives `0-1 White resigns`, scoresheet `White resigns 0-1`, files `white_resigns` by human), and the fixed-nodes game seed 6 now ends `Black resigns 1-0` at ply 83 (it was mate at ply 87) with both files carrying the 5 scores (−1102, −1227, −1295, −999994, −1884).
- **Self-play** (`node tools/selfplay_wasm.js 20 1 10 20000`, with and without `RESIGN=0`; the games are the same up to the resignation): 14 of 20 games ended by resignation, 3 by mate, 3 drawn. Of the 14, 12 would have ended in mate for the same winner, on average 18 plies later (median 10, range 2–48 plies); 2 would have been draws with both sides at 20,000 nodes (seed 5: White resigned at ply 82, the game ends in stalemate at ply 102; seed 11: Black resigned at ply 179, the game ends by the 50-move rule at ply 273).
- Deviations: the resignation replaces the 5th bad move (the move is not played), so the files hold 4 played moves' scores plus the final search; the 2 resigned-but-drawable self-play games show the −700 / 5-move rule can give up positions a weak engine would not convert — kept as specified, the threshold and count are constants in `Chess.Game` if Robert wants them stricter.

## 20. v0.8 as landed (time use, endgame search, progress pressure, 2026-11-28)

Context: in Robert's v0.7 game (seed 1131323919) White was about +2 (rook v knight) from move ~70, shuffled ~50 moves while the score drifted to +0.2, then 122.Rd5? Nc3 lost the rook with both clocks under a minute (1 s thinks); single thinks of 35 s and 42 s overshot their budget. Fitness weights, resignation and the UI are unchanged; no new fitness terms.

- **Time use** (`Chess.Game`): the target is `(clock − 10 s reserve) / moves left` with moves left = `max (25, 40 − moves played)` (so never more than 1/25 of the usable clock, also after move 40), ×2 in critical positions as before, /2 in the first 4 moves; then capped at **5 % of the remaining clock** (`Max_Think_Pct`, and 60 s absolute). The old rounding of the usable clock to 10 s steps is gone (it made 15 s clocks think 0 ms). New `Think_Hard_Ms = min (1.5 × target, 5 % cap)` (export `ce_think_hard_ms`). The 0.5 s minimum between Auto moves stays; inside the 10 s reserve the pause becomes `max (50 ms, clock / 40)` (`Pace_Ms`) so a short clock is not eaten by the pause itself.
- **Hard stop** (worker, `web/template.html`): after every 10,000-node slice the worker re-plans the node limits from the measured speed; the hard node limit is `nodes + 0.8 × (hard − elapsed) × slowest recent slice speed`, and once past the hard time the next step stops at once (last completed depth is used). The search core already aborts inside a root move when the node limit is hit.
- **Endgame search** (`Chess.Search`): `Endgame` when the non-pawn material of both sides together is ≤ 1500 at the root (`Endgame_Material`). Then a pawn push to the 6th/7th rank (own view) is extended one ply (not in quiescence, not near `Max_Ply`); quiescence also searches pushes to the 7th/promotions; late-move reductions run only when not `Endgame` (and never on an extended move).
- **Progress pressure** (`Chess.Search`): if one side is ≥ 100 cp ahead on material at the root (`Ahead_Margin`), every draw found in the tree — repetition, 50-move rule, stalemate, dead position (checked only right after a capture) — scores the Draw weight (300 cp) **against** that side and for the other one, instead of the usual leaf value. One rule, existing weight; no new term. Nodes whose subtree saw such a draw are not stored in the TT (`Draw_Hits`), so a path-dependent score does not leak to other paths. Without the stalemate/dead-position part the first version sacrificed the queen in KQ v K near halfmove 100 (a bare K v K evaluated ~0, better than −300).
- **Endgame test set** (`tests/endgame.adb`, native): `endgame [move_nodes] [max_plies] [depth_nodes] [case] [v]`; 10 positions (KQ v K ×2, KR v K ×2, K+P v K, Lucena, R+3P v 3P, R+2P v N+2P, R+P v N, and R v N as a draw control); prints the depth reached at a node budget and plays the position out at fixed nodes per move, reporting result and plies.
- **Measured, endgame set** (200,000 nodes per move, at most 200 plies; depth at 1,000,000 nodes), v0.7 → v0.8:

  | Case | depth | play |
  |---|---|---|
  | KQ v K | 9 → 7 | mate in 45 → mate in 73 plies |
  | KR v K | 10 → 9 | 50-move draw → 50-move draw |
  | K+P v K | 17 → 11 | mate in 35 → mate in 69 |
  | Lucena | 11 → 10 | 50-move draw (127) → 50-move draw (155) |
  | R+3P v 3P | 9 → 8 | mate in 55 → mate in 41 |
  | R+2P v N+2P | 10 → 9 | mate in 51 → mate in 43 |
  | R v N (draw control) | 10 → 9 | White **lost the rook**, draw by material at ply 20 → kept the rook, 50-move draw |
  | KQ v K (2) | 10 → 7 | mate in 59 → 50-move draw |
  | KR v K (2) | 10 → 9 | 50-move draw → mate in 89 |
  | R+P v N | 10 → 9 | mate in 63 → mate in 65 |

  Both versions convert 6 of 9 winning cases at this node count; v0.8 no longer drops the rook in R v N and wins one KR v K, but misses one KQ v K. Nominal depth is lower at the same nodes (no LMR in endgames, extensions, fewer TT stores after contempt draws). Middlegame bench (`tests/bench.adb`, 1M nodes): mean depth 7.875 → 7.5 (5 of 8 positions identical; 3 with a side ahead lose a ply from the TT rule).
- **Head-to-head** (`node tools/h2h_wasm.js v08.wasm v07.wasm 20 201 100000`): v0.8 10 – v0.7 10 (+8 −8 =4); median depth 6 for both, mean 5.87 vs 6.23. One game lasted 599 plies (v0.8 won it).
- **Time use, browser** (Chromium, 10-minute clocks, worker mode, both Auto, `tools`-style Playwright run, think = clock time per move): with the first hard-stop version (10 % margin, cumulative speed) seed 31337 ended `White resigns` at ply 122 with 116.7 s / 115.6 s left, longest thinks 19.8 s and 24.9 s, worst 6.0 % of the clock; seed 84026142 went 302 plies with 6.8 s / 12.1 s left, longest 22.0 s, but one think of 19.1 s at 203.8 s left (9.4 %, cap 10.2 s), and inside the reserve both sides played 0.2–0.5 s moves for the last ~30 moves. With the final version (20 % margin, slowest recent slice speed): seed 84026142 `White resigns` at ply 88, 194.7 s / 201.6 s left, longest 20.9 s / 17.3 s, worst 4.98 % / 4.81 %; seed 31337 `Black resigns` at ply 125, 126.6 s / 116.6 s left, longest 24.1 s / 20.0 s, worst 5.05 % / 4.98 % (0.26 s over the cap at most). v0.7 had seen 35 s and 42 s thinks.
- Deviations / open: a very long game (150 moves a side) still ends up inside the 10 s reserve with sub-second moves — the 25-moves-left floor spends more early, as briefed; endgame conversion did not improve overall at fixed nodes (6/9 both), it changed which cases convert.

## 21. v0.9 as landed (draw scoring, time reserve, endgames, two new terms, Debug, 2026-11-28)

Context: Robert's v0.7/v0.8 game files showed draws scored as if they were not draws: 89.Re4+ Kxe4 stalemate (Black +592 for Kxe4, White −540 for Re4+), seed 1855773758 Ra2+ 297 into a threefold, seed 791705019 a fifty-move draw at ±2.7 with level material, seed 447507007 148.Rb8 Rxb8 149.Kxb8 to bare kings scored +313 by White and +298 by Black; long 10-minute games (150–204 moves) had 520–555 s gone by move 80–100 and then played at 100–500 ms (depth 2); Black failed to convert R+B+2P (≈ +2.3) and Q v R+2P; early king walks (6...Kf8, 22.Kf1, Kf1/Ke2); and the v0.8 F9 report for seed 447507007 said the end-of-game files were not written.

- **Draws in search** (`Chess.Search`): the cause was that a stalemate, a repetition without a side ahead and a dead position without a side ahead went to the ordinary leaf evaluation — material and all other terms plus the Draw term, whose sign depended on who made the last move (`Mat >= 0` → −1 for the mover, so with level material each side saw the draw as good for itself). Now every draw returns one value from the root's view and nothing else: 0 when nobody is ≥ 100 cp ahead on material at the root, else −Draw weight (−300) for the side ahead and +300 for the other side, by the side to move at the draw node. Draws covered: stalemate, repetition (a position seen before on the path or in the game — the opponent can claim the third occurrence), the 50-move rule, and dead positions right after a capture (`Is_Dead`: FIDE dead material, plus no pawn/rook/queen with at most one minor each). Mate is checked first. Repetition/50-move results depend on the path, so a node with one below is not stored in the TT (as in v0.8, now for all such draws, not only with contempt). Terminal root moves have no reply (there is none to show).
- **Draws in `Evaluate`** (term breakdown in the game files, and any non-search use): a drawn position returns only the Draw term (−1 a pawn or more ahead, +1 behind, 0 level), all other values 0.
- **The side ahead** avoids repetitions and trades into dead material through the contempt value above, and an Auto side **does not claim** a threefold/50-move draw while it is ≥ 100 cp ahead on material (`Chess.Game.Auto_Claims`); the side behind or level claims as before.
- **Time use** (`Chess.Game`): moves left = max (40, 60 − own moves played, ¾ × own moves played) — a game at move 100 plans for 75 more; target = (clock − 10 s reserve) / moves left (×2 critical, ½ in moves 1–4), at least **1 s while the usable clock covers 30 such thinks** (clock ≥ 40 s), capped at 5 % of the clock (hard stop 1.5 × target, same cap). Planning model for a 200-move game (think ≈ 0.75 × target): about 106 s left at move 100 (v0.8: ~36 s), 1 s thinks until about move 150.
- **Endgame search**: `Endgame_Material` 1500 → 2000 (R+B v R counts). Besides v0.8's pushes to the 6th/7th, a **passed pawn** pushed to its 5th rank or beyond is extended one ply (passed-pawn pushes and pawn races of both sides go deeper), and quiescence also searches passed-pawn pushes to the 6th.
- **New fitness terms** (Robert's OK, t34u), appended to the term order (ABI: `ce_term_count` 16; game files `W`/`terms` now carry `mopup`, `devord`):
  - `Mop_Up`, weight **600** (6 cp per unit): for a side ≥ 200 cp ahead whose opponent has at most 500 in pieces and who has at least 500 in pieces itself (K+R/K+Q v K, Q v R+P, R+B v R…): 3 × the enemy king's Manhattan distance from the centre (0–6) + 14 − the distance between the kings; ours minus theirs.
  - `Develop_Order`, weight **3000** (30 cp per violation): one violation per queen off d1/d8 and per rook off its corner (a castled rook on f1/d1 counts as home) in the first 12 own moves while a minor is still on its home square, and one for a king off e1/a1/b1/c1/g1/h1 (mirrored) while the opponent has ≥ 1300 in pieces — an early king walk costs the same as an early queen or rook move; theirs minus ours. Seed 12345's fixed-node line now plays 3...Nc6 where v0.8 played 3...Qd6.
  - Both weights are jittered ±5 % per side like the others; the actual values are in each file's `W`.
- **Debug toggle** replaces "Auto resigns" in the bottom bar (off by default, stored like the Auto flags, sent after every NEW; `ce_set_debug`/`ce_debug`): each Auto move thinks a fixed 100 ms and waits at most 100 ms, whatever the clock; game files carry `custom.debug` and the F9 state `debug`. Auto now always resigns by the v0.7 rule (`auto_resign_on: true`); `ce_set_auto_resign` stays for the Node test tools. The human Resign button and its confirmation are unchanged. (The older "Debug" button in the tool area still opens the F9 report.)
- **Game end files** (F9 report seed 447507007): the page had called its download for both files (`side_files` event present), but nothing arrived, and `state.ended` (meaning "session ended by EXIT") was false. Most likely the browser held the second, gesture-less download and the blob URL was revoked after 2 s. Now Ada hands every game end over exactly once (`Chess.Game.Take_End`, export `ce_take_end`; re-armed by New_Game), polled from both the change handler and the 50 ms game loop, so no ending can skip the files; the second file follows 0.4 s after the first and blob URLs live 5 minutes; the F9 state has `ended` (game over or session ended), `game_over` and `session_ended`.

- **Measured.** Native smoke 93/93 (new: 9 draw cases written first and failing on v0.8 — stalemate level +364, threefold level −320, fifty-move level −320, bare kings level +316 — Auto claim rule, both terms, time floor, Debug, game-end hand-over for 8 ending kinds), perft OK. Endgame set (200,000 nodes per move, ≤ 200 plies), v0.8 → v0.9: KQ v K mate 73 → 17 plies; KR v K 50-move draw → mate 47; K+P v K mate 69 → 31; Lucena 50-move draw → mate 117; R+3P v 3P 41 → 39; R+2P v N+2P 43 → 43; R v N (draw control) draw → draw; KQ v K (2) 50-move draw → mate 17; KR v K (2) 89 → 29; R+P v N 65 → 99; new R+B+2P v R+P 50-move draw → mate 71; new Q v R+2P 50-move draw → mate 147. Conversions **11/11 vs 6/11**, the draw control still drawn. Middlegame bench (1M nodes) mean depth 7.5 → 7.375 (one position 9 → 8; the two new terms make `Evaluate` ~4 % slower). Head-to-head v0.9 v v0.8 (`h2h_wasm.js`, 50,000 nodes per move, 20 games, seeds 301–320): 10.5 – 9.5 (+8 −7 =5). Browser time game (Chromium, 10 min, seed 447507007): ended White resigns at ply 122 with 221.8 s / 212.9 s left (v0.8 time games: ~116 s at the same length), longest think 20.0 s (4.0 % of the clock).

## 22. v0.10 as landed (progress, passed pawns, endgame time, king safety, Report, seed field, 2026-11-28)

Context: Robert's games — normal speed seed 1229508347 (Black ≈ +1 shuffling a bishop on moves 59–86 with the fifty-move clock at 57; after 86.Bd6 Bxd6 87.cxd6 Black scored +1.8 and lost the edge to 96.d8=Q), Debug seed 650586440 (queen shuffle on moves 31–47 while far ahead), 1–2 s thinks at critical endgame moments with 110–121 s left, and early pawn storms in front of an uncastled king (2...g5, 4...h5, 5...g4, 7...f5) with kings walking to f6. Search, draw rules, resignation, Debug and game-file writing are unchanged.

- **New fitness terms**, appended to the term order (`ce_term_count` 19; game files' `terms` gain `prog`, `passed`, `kcentre`, and `W` their weights, jittered ±5 % per side like the others):
  - `Progress`, weight **50** (0.5 cp per halfmove): a side ≥ 100 cp ahead on material gets minus the fifty-move clock (0–100) — up to −50 cp near clock 100 (−28 at clock 56), so a pawn move or capture (clock back to 0) beats shuffling; ours minus theirs. Repetitions inside the search already score the full Draw weight (−300) against the side ahead since v0.9, so no further repetition cost was added.
  - `Passed_Pawn`, weight **2500** (25 cp per unit): a passed pawn (no enemy pawn ahead on its file or the next ones) on its relative 6th rank 1 unit, 7th 2 units, +2 units if the enemy king is outside the pawn's square (rule of the square: the king's distance to the promotion square exceeds the pushes left, +1 when the defender is to move); ours minus theirs. E.g. 87.cxd6 with Black's king on h7: +75 cp for White on top of the pawn-advance term.
  - `King_Centre`, weight **1000** (10 cp per unit): one unit for a king on the d/e/f file after the side's 12th move while the opponent still has a queen, and one per own f/g/h pawn off its 2nd rank while the king is still on e1/e8 (before castling); theirs minus ours. It adds to v0.9's `Develop_Order` (a king walk off the back rank still costs 30 cp there).
- **Endgame time** (`Chess.Game`): when the non-pawn material of both sides is at most `Chess.Search.Endgame_Material` (2000) and the side has more than 60 s, the think target is doubled (the same ×2 as a critical position, not on top of it); the 1 s floor, the 5 % cap, the hard stop and the 10 s reserve are unchanged. Example: move 60 with 200 s left, 4.3 s in a middlegame, 8.6 s in a bishop ending.
- **Report button**: the F9 button's label is "Report" / "Bericht" / "Informe" / "Rapport", so only the toggle is called "Debug".
- **Seed field** next to NEW ("Seed", placeholder "random"): a whole number 1 … 2147483646 typed there is used by the next NEW (then the field clears); empty or invalid means a random seed; `?seed=` still sets the first game.

- **Results (fixed nodes)**: endgame set 11/11 converted, R v N control still drawn (KQ v K 37 plies, KR v K 33, KP v K 19, Lucena 53, R+3P v 3P 55, R+2P v N+2P 35, KQ v K (2) 17, KR v K (2) 53, R+P v N 51, R+B+2P v R+P 189, Q v R+2P 79; Lucena, R+P v N and Q v R+2P are much shorter than in v0.9, R+B+2P v R+P longer). Head-to-head v0.10 vs v0.9, 20 games at 50 000 nodes per move, colours alternating, seeds 401–420: 13.5–6.5 (+13 =1 −6). Middlegame bench: mean depth 7.375 at 1M nodes for both versions, 173 vs 171 knps back to back.
- **Caveats**: "queens on" means the opponent still has a queen; the progress term counts material only (not positional leads); the passed-pawn square test ignores pieces in the way and the defender's other pieces.

## 23. v0.11 as landed (feature freeze: simpler Auto move choice, SPARK preparation, 2026-11-28)

Robert's OK t47u. No new terms, no weight changes, no change in play: every check below reproduces v0.10 exactly. SPARK_Mode is not turned on yet.

- **Freeze and baseline.** Tag `v0.10` on `48b90ce` (pushed). `tests/baseline_v0.10/` holds the v0.10 reference as text and `run.sh` to rerun it against any tree: `tests/baseline.adb` searches 30 positions (6 openings, 9 middlegames, 3 king-centre, 2 passed-pawn, 1 progress, 9 endgames including KRBPP v KRP) at fixed depth 6 and 7 with no node limits and prints best move, score, depth, nodes, top three and the static 19-term breakdown; 10 Debug self-play games at 20,000 nodes per move (`DEBUG=1 node tools/selfplay_wasm.js 10 1 10 20000`; the tool gained `DEBUG=1` and `WASM=file`); a 10-game head-to-head of v0.10 against itself (50,000 nodes, seeds 401–410) as the per-game reference.
- **One evaluation entry point** (`Chess.Fitness`). `Evaluate` gathers shared facts once (material summary, both attack maps, the occupied squares, home minors) and then fills `Values (T) := W (T) * Feature (T) / 100` for every term in ABI order; `Feature` is a single case over the 19 terms, each a small named function (`Pawn_Advance_F`, `Hanging_F`, `Passed_Pawn_F`, `King_Centre_F`, …) or a one-line expression. The drawn-position rule is the named predicate `Is_Draw` (only the Draw term is scored, as since v0.9). The move-only terms the search adds along the path are `Move_Bonus` in the same package (no copy of the weights' arithmetic in the search any more). The attack maps walk the occupied squares instead of all 128.
- **One material / phase helper** (new `Chess.Material`): piece values, a `Summary` (White's lead, non-pawn material and queens per side), `Is_Ahead` / `Has_Ahead` / `Ahead_Side` with `Ahead_Margin` = 100, `Is_Endgame` with `Endgame_Material` = 2000, and `Is_Passed`. Used by Progress (the side ahead), the Draw term and the search's draw score for a side ahead, King_Centre (opponent's queens), Mop_Up and Develop_Order (non-pawn material), the search root (endgame and side ahead), endgame think time and the Auto draw claim. `Chess.Search.Endgame_Material`, `Chess.Search.Ahead_Margin` and `Chess.Fitness.Progress_Lead` now name these constants; `Is_Dead` moved to `Chess.Rules`.
- **Search** (`Chess.Search`). Pruning and extension rules are named predicates with named bounds: `Null_Move_Allowed` (`Null_Min_Depth` 3) with `Null_Reduction` (3 from `Null_Deep_Depth` 7, else 2), `Late_Move_Reduction` (`LMR_Min_Depth` 3, from the `LMR_First_Move` = 4th move, below `Killer_2_Key`), `Searched_Here` (the quiescence move set) and `Extension` (`Extension_Ply_Margin` 16 below `Max_Ply`). Ordering keys are constants (`TT_Move_Key` 30,000, `Killer_1_Key` 5,000, `Killer_2_Key` 4,000). The two copies of the stable root-order sort became `Sort_Order`, the history clear/age loops `Scale_History`; the search's own copies of `Is_Passed`, `Material_Lead`, `Non_Pawn_Material` and the unused `Non_Pawn` field are gone.
- **Decisions** (new `Chess.Policy`, `Pure`, no state): think target (including the v0.10 endgame double time), hard stop, cap, pace, node budget, resignation run and rule, Auto draw claim, as functions of plain numbers. `Chess.Game` gathers the inputs (`Think_Facts`) and acts; its constants `Reserve_Ms`, `Debug_Think_Ms`, `Resign_Score`, `Resign_Moves`, `Auto_Interval` name the Policy ones.
- **Bounded data, no access types, explicit state.** Move lists (256), the TT (65,536 entries), killers, history, path keys and game histories were already fixed-size arrays in records; the core has no access types, no heap and no tasking. The only package-level state is in `Chess.API` (the one `Game_State` and the text buffer the host reads), the boundary to JavaScript; every core subprogram gets its state as a parameter. The test programs keep their heap-allocated states (they are not core).
- **Verification against the baseline** (all identical): fixed-depth search at depth 6 and depth 7 — best move 30/30 and 30/30, every score, every top-three line, every node count and every static term value the same; Debug self-play 10/10 games with the same result and ply count; head-to-head v0.11 v v0.10, 10 games (seeds 401–410) and 20 games (seeds 401–420, 50,000 nodes): every game has the same result and length as v0.10 v v0.10, totals 4.5–5.5 and 11–9 for the engine playing as A, same as the v0.10 self-match; endgame set (200,000 nodes per move): all 12 cases line-for-line identical to v0.10 (11/11 conversions, R v N drawn). Native smoke 97 ok, perft OK, 0 warnings (`-gnatwa -gnatwe` native and wasm). Middlegame bench, two back-to-back runs each: v0.10 189 / 194 knps, v0.11 195 / 192 knps, mean depth 7.375 both.
- **Line counts** (`wc -l`, spec + body), v0.10 → v0.11: `Chess.Fitness` 433 → 572 (one function per term plus comments), `Chess.Search` 890 → 855, `Chess.Game` 850 → 795, `Chess.Rules` 93 → 120 (`Is_Dead`), new `Chess.Material` 112, new `Chess.Policy` 105; API, board, movegen, notation, random, types, zobrist unchanged. Core total 4,240 → 4,533.
- **Caveats.** The code is longer, not shorter: the term functions, named predicates and the two new packages carry their own headers and comments. The term breakdown in the game files and the API is unchanged; in fixed-depth search a tie between root moves is still broken by root order in the baseline tool and by the game's seeded RNG in play, exactly as in v0.10.

