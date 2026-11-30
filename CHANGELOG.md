# Changelog

Status notes moved from the README. Newer releases go at the top.

## v0.11

Status: **v0.11** (feature freeze; same play as v0.10, code prepared for SPARK) — items 1–3 plus the core of the search (items 6–7): Auto players search in a Web Worker (iterative-deepening alpha-beta + quiescence + transposition table, killers + history ordering, null move, PVS and late-move reductions over the fitness) with think time from their own clock (at most 5 % of it per move, planning for at least 40 more moves and more in long games, 1 s minimum while the clock allows; endgame passed-pawn extensions; every draw scores as a draw, bad for the side ahead; mop-up, development-order, progress, passed-pawn and king-centre terms; endgames get twice the think time while over a minute is left) and a 'White/Black thinking…' overlay; `?nodes=N` gives a fixed node budget for exact seeded replays; human moves by click with a promotion picker; clocks; paper-style scoresheet (`# | White | Black`, second block from move 26, click a move to view it) with result; resignation (Auto resigns after 5 own scores ≤ −700 when the opponent can still mate; a Debug toggle gives 100 ms thinks; Resign button with confirmation for a human side); replay; all draw rules; one compact report file per side on ⏸ and at game end. Settings and weight evolution arrive in later items.
