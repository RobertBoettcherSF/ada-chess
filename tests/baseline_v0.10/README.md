# v0.10 freeze baseline (v0.11 item 1)

Recorded on 2026-11-28 from tag `v0.10` (`48b90ce`); the wasm built from the tag is byte-identical to the one built from the tree used here. Rerun everything with `tests/baseline_v0.10/run.sh` (it builds the tag's wasm in a temporary worktree and diffs the current tree against these files).

| File | What |
| --- | --- |
| `search_d6.txt`, `search_d7.txt` | `obj/tests/baseline 6` / `7` (`tests/baseline.adb`): 30 positions (6 openings, 9 middlegames, 3 king-centre, 2 passed-pawn, 1 progress, 9 endgames incl. KRBPP v KRP), fixed depth, default weights, TT and pruning on, no node or root-move limits. Per position: best move, score, completed depth, nodes, top three with scores, and the static Evaluate total and 19-term breakdown (Us = the side that just moved). |
| `selfplay_debug.txt` | `DEBUG=1 node tools/selfplay_wasm.js 10 1 10 20000`: 10 Debug self-play games, seeds 1–10, 20,000 nodes per move (reproducible), result and ply count. |
| `h2h_v010_v010.txt` | `node tools/h2h_wasm.js A B 10 401 50000` with v0.10 on both sides: the per-game reference for "new build v v0.10" (an unchanged engine reproduces every line). |
| `h2h_v010_v09_50k_401-420.txt` | The v0.10 release head-to-head against v0.9 (20 games, 50,000 nodes, seeds 401–420): 13.5 – 6.5. |

Ties: when several root moves share the best score, the baseline lists the first one in the search's root order (the page breaks such ties with the game's seeded RNG), so an identical engine reproduces the same first move.
