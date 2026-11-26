# Web-safe Ada subset — ada-chess

Checklist copied from the ada-bot-brain `PRACTICES.md` template (D-001) and ticked for this repo's engine core (`src/`). Native runners and tests (`tests/`) may use `Text_IO` and handlers; they are not the core.

Ticked for items 1–2 (`Chess`, `Chess.Types`, `Chess.Zobrist`, `Chess.Random`, `Chess.Board`, `Chess.Movegen`, `Chess.Notation`, `Chess.Game`, `Chess.API`):

- [x] No tasking
- [x] No heap, allocators, or unbounded containers
- [x] No exception handlers (the AdaWebPack runtime's last-chance handler reports file and line to the host through `__gnat_put_exception`)
- [x] No `Text_IO` or other OS/file units
- [x] Fixed-size arrays and records only
- [x] No access types, and no `Unchecked_Conversion` of a record address (the FEN buffer is passed as an address + length, D-004)
- [x] Contracts and ranged subtypes on quantities (`Square`, `File_Index`, `Rank_Index`, `Halfmove_Count`, `Fullmove_Count`, `Centipawns`; `Is_Valid` as `Post`)
- [x] Functions have no side effects; pass world and RNG state in; no hidden globals (the one game state is owned by `Chess.API`, set by `ce_init`)
- [x] Fixed point where native and wasm results must match; no `Math.random` or wall-clock in rules (integers only; the RNG state lives in the game record and is seeded by the host; the clock only counts elapsed ms passed in by the host)
- [x] English identifiers

Checked again for v0.3 (`Chess.Rules`, `Chess.Fitness`, new `Chess.Game`): same subset; the only heap use is the native-only `tests/selfplay.adb` runner, outside `src/`.

v0.5: `Chess.Search` gained a transposition table inside the search state (no globals; cleared with a loop, not an aggregate, to avoid a large stack temporary in wasm). The Web Worker is page-side JS; it runs the same module and calls only exported integer functions.

v0.6: the history table (2 × 128 × 128 naturals, 128 KB) lives in the search state and is cleared and aged with loops; the null move saves and restores the whole position record (no allocation). New export `ce_nav_to` takes and returns integers only.
