#!/bin/sh
# Reruns the v0.11 freeze baseline against the current tree and compares it
# with the v0.10 files saved here. Needs GNAT 12.3 + gprbuild on the PATH
# (see BUILD notes), AdaWebPack for ./build.sh, Node 18+ and git.
#   tests/baseline_v0.10/run.sh [out_dir]      (default obj/baseline)
# Steps:
#   1. native: obj/tests/baseline 6 and 7 (30 positions, fixed depth)
#   2. wasm: the tag v0.10 is built in a temporary worktree (obj/v010.wasm)
#      and the current tree with ./build.sh (obj/wasm/chess.wasm)
#   3. Debug self-play, 10 seeds at 20,000 nodes per move (current build)
#   4. head-to-head current vs v0.10, 10 games at 50,000 nodes, seeds 401-410
#   5. diff against the saved v0.10 files
set -e
cd "$(dirname "$0")/../.."
OUT=${1:-obj/baseline}
mkdir -p "$OUT"
CFG=${GNAT_CONFIG:-$HOME/toolchains/gnat-12.3/gnat12.cgpr}
gprbuild -q -p --config="$CFG" -P tests/tests.gpr
./obj/tests/baseline 6 > "$OUT/search_d6.txt"
./obj/tests/baseline 7 > "$OUT/search_d7.txt"
if [ ! -f obj/v010.wasm ]; then
  rm -rf obj/v010-tree
  git worktree add -q --detach obj/v010-tree v0.10
  (cd obj/v010-tree && ./build.sh >/dev/null)
  cp obj/v010-tree/obj/wasm/chess.wasm obj/v010.wasm
  git worktree remove --force obj/v010-tree
fi
./build.sh > /dev/null
cp obj/wasm/chess.wasm "$OUT/current.wasm"
DEBUG=1 WASM="$OUT/current.wasm" node tools/selfplay_wasm.js 10 1 10 20000 | grep -v "wall s" > "$OUT/selfplay_debug.txt"
node tools/h2h_wasm.js "$OUT/current.wasm" obj/v010.wasm 10 401 50000 | sed 's/, knps [0-9]*//' > "$OUT/h2h.txt"
for F in search_d6.txt search_d7.txt selfplay_debug.txt; do
  if diff -u "tests/baseline_v0.10/$F" "$OUT/$F" > "$OUT/$F.diff"; then echo "$F: identical"; else echo "$F: DIFFERS (see $OUT/$F.diff)"; fi
done
if diff -u "tests/baseline_v0.10/h2h_v010_v010.txt" "$OUT/h2h.txt" | grep '^[-+]game' > "$OUT/h2h.txt.diff"; then
  echo "h2h: game results differ from v0.10 v v0.10 (see $OUT/h2h.txt.diff)"
else
  echo "h2h: every game identical to v0.10 v v0.10"
fi
