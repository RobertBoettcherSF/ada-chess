// Self-play with the exact WebAssembly the page runs (Node 18+):
//   node tools/selfplay_wasm.js [games] [first_seed] [base_minutes] [fixed_nodes] [verbose]
// RESIGN=0 turns 'Auto resigns' off (same games up to where a side would resign).
// DEBUG=1 turns the Debug toggle on (100 ms thinks; with fixed_nodes the node
// budget still decides, so the games are reproducible). WASM=file picks
// another build than obj/wasm/chess.wasm.
// Both sides Auto, 50 ms ticks as in the browser (simulated time), the
// search on the same thread (the page's no-worker mode). With fixed_nodes
// the games are the ones the page plays with ?seed=S&nodes=N.
const fs = require("fs");
const path = require("path");
const games = Number(process.argv[2] || 20), first = Number(process.argv[3] || 1);
const baseMs = Number(process.argv[4] || 10) * 60000;
const fixedNodes = Number(process.argv[5] || 0), verbose = !!process.argv[6];
const bytes = fs.readFileSync(process.env.WASM || path.join(__dirname, "..", "obj", "wasm", "chess.wasm"));
const mod = new WebAssembly.Module(bytes);
const STATUS = ["ongoing", "white_mates", "black_mates", "stalemate", "white_flag_fall", "black_flag_fall",
  "draw_threefold", "draw_fifty", "draw_fivefold", "draw_seventy_five", "draw_dead_position", "draw_flag_no_mate", "ply_limit", "white_resigns", "black_resigns"];
const RES = ["*", "1-0", "0-1", "1/2-1/2"];
const byRes = {}, byStatus = {}, depths = {};
let plies = 0, nodes = 0, moves = 0, t0 = Date.now(), maxTick = 0;
for (let g = 0; g < games; g++) {
  const a = new WebAssembly.Instance(mod, { env: { __gnat_put_exception() { throw new Error("Ada exception"); } } }).exports;
  a.ce_init(); a.ce_new_game(first + g, baseMs); a.ce_set_fixed_nodes(fixedNodes); if (process.env.RESIGN === "0") a.ce_set_auto_resign(0);
  if (process.env.DEBUG === "1") a.ce_set_debug(1);
  a.ce_toggle_run();
  let ticks = 0;
  while (a.ce_status() === 0 && ticks < 2e6) {
    const s = Date.now(); a.ce_tick(50); maxTick = Math.max(maxTick, Date.now() - s); ticks++;
  }
  const n = a.ce_plies();
  for (let p = 1; p <= n; p++) { const d = a.ce_ply_depth(p); depths[d] = (depths[d] || 0) + 1; nodes += a.ce_ply_nodes(p); moves++; }
  plies += n;
  const r = RES[a.ce_result()], st = STATUS[a.ce_status()];
  byRes[r] = (byRes[r] || 0) + 1; byStatus[st] = (byStatus[st] || 0) + 1;
  console.log(`seed ${first + g}: ${r} ${st} ${n} plies, clocks ${a.ce_clock(0)} / ${a.ce_clock(1)} ms`);
  if (verbose) {
    const td = new TextDecoder(), sans = [];
    for (let p = 1; p <= n; p++) sans.push(td.decode(new Uint8Array(a.memory.buffer, a.ce_text_ptr(), a.ce_san(p))));
    console.log(sans.join(" "));
  }
}
console.log("results", JSON.stringify(byRes), "reasons", JSON.stringify(byStatus));
console.log("average plies", (plies / games).toFixed(1), "depth histogram", JSON.stringify(depths),
  "avg nodes/move", Math.round(nodes / moves), "wall s", ((Date.now() - t0) / 1000).toFixed(0), "max tick ms", maxTick);
