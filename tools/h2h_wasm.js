// Head-to-head of two builds of the WebAssembly core (Node 18+):
//   node tools/h2h_wasm.js A.wasm B.wasm [games] [first_seed] [fixed_nodes] [base_minutes]
// Each game is played by two instances; the side to move thinks in its
// own instance with the worker-style API (ce_search_start/step) at a fixed
// node budget, and the move is replayed in the other one by move code.
// Colours alternate: A is White in games with an even index.
const fs = require("fs");
const [fa, fb] = [process.argv[2], process.argv[3]];
const games = Number(process.argv[4] || 10), first = Number(process.argv[5] || 1);
const fixed = Number(process.argv[6] || 100000), baseMs = Number(process.argv[7] || 99) * 60000;
const mods = [fa, fb].map(f => new WebAssembly.Module(fs.readFileSync(f)));
const RES = ["*", "1-0", "0-1", "1/2-1/2"];
const score = [0, 0], depth = [[], []], nps = [[0, 0], [0, 0]];
const env = { env: { __gnat_put_exception() { throw new Error("Ada exception"); } } };
for (let g = 0; g < games; g++) {
  // Per engine: a game instance (both sides Auto, external search) and a
  // worker instance that searches, as the page and its Web Worker do.
  const gi = mods.map(m => new WebAssembly.Instance(m, env).exports);
  const wi = mods.map(m => new WebAssembly.Instance(m, env).exports);
  for (const a of [...gi, ...wi]) { a.ce_init(); a.ce_new_game(first + g, baseMs); a.ce_set_fixed_nodes(fixed); }
  for (const a of gi) { a.ce_set_external(1); a.ce_set_auto(0, 1); a.ce_set_auto(1, 1); }
  const white = g % 2 === 0 ? 0 : 1;              // engine index playing White
  let guard = 0;
  while (gi[0].ce_status() === 0 && guard++ < 1000) {
    const side = gi[0].ce_side_to_move();
    const e = side === 0 ? white : 1 - white, a = gi[e], w = wi[e];
    a.ce_toggle_run();
    const before = a.ce_plies();
    for (let k = 0; k < 20 && !a.ce_think_pending() && a.ce_plies() === before; k++) a.ce_tick(1);
    if (a.ce_think_pending()) {
      const budget = a.ce_think_budget(), t0 = process.hrtime.bigint();
      w.ce_search_start(budget, 2 * budget);
      while (w.ce_search_step(1e9) === 0) {}
      const ms = Number(process.hrtime.bigint() - t0) / 1e6;
      depth[e].push(w.ce_sr_depth()); nps[e][0] += w.ce_sr_nodes(); nps[e][1] += ms;
      for (let i = 1; i <= w.ce_sr_count(); i++) a.ce_sr_set(i, w.ce_sr_score(i), w.ce_sr_exact(i), w.ce_sr_reply(i));
      if (!a.ce_sr_finish(w.ce_sr_count(), w.ce_sr_depth(), w.ce_sr_nodes())) throw new Error("finish refused");
    }
    for (let k = 0; k < 20 && a.ce_plies() === before && a.ce_status() === 0; k++) a.ce_tick(600);
    if (a.ce_running()) a.ce_toggle_run();
    if (a.ce_plies() === before) { if (a.ce_status() !== 0) break; throw new Error("no move at ply " + before); }
    const code = a.ce_move_code(a.ce_plies());
    for (const x of [gi[1 - e], wi[0], wi[1]]) if (!x.ce_play_code(code)) throw new Error("replay failed");
    if (gi[1 - e].ce_status() !== 0 && a.ce_status() === 0) break;
  }
  const r = gi[0].ce_status() !== 0 ? gi[0].ce_result() : gi[1].ce_result();
  if (r === 1) score[white] += 1; else if (r === 2) score[1 - white] += 1; else if (r === 3) { score[0] += .5; score[1] += .5; }
  console.log(`game ${g + 1} seed ${first + g}: ${white === 0 ? "A" : "B"} white, ${RES[r]} in ${gi[0].ce_plies()} plies`);
}
const med = a => { const s = [...a].sort((x, y) => x - y); return s[Math.floor(s.length / 2)]; };
for (const e of [0, 1]) console.log(`${e ? "B" : "A"} ${[fa, fb][e]}: ${score[e]} pts, median depth ${med(depth[e])}, mean depth ${(depth[e].reduce((x, y) => x + y, 0) / depth[e].length).toFixed(2)}, knps ${(nps[e][0] / nps[e][1]).toFixed(0)}`);
