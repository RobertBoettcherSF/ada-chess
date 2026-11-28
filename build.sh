#!/bin/sh
# Builds the Ada core to WebAssembly (AdaWebPack 24, D-006, D-027) and
# embeds it into one self-contained page: docs/index.html + docs/version.txt
# (D-005). Never downloads a toolchain (D-016): run tools/get-toolchain.sh
# once, with Robert's agreement, if ADAWEBPACK is missing.
set -e
cd "$(dirname "$0")"
ADAWEBPACK=${ADAWEBPACK:-$HOME/toolchains/adawebpack-24}
CC=$ADAWEBPACK/usr/bin/llvm-gcc
RTS=$ADAWEBPACK/usr/lib/rts-native
if [ ! -x "$CC" ]; then
  echo "AdaWebPack not found at $ADAWEBPACK (set ADAWEBPACK, or run tools/get-toolchain.sh once with agreement)"
  exit 1
fi
LD=$(command -v wasm-ld || ls /usr/bin/wasm-ld-* 2>/dev/null | tail -1 || true)
if [ -z "$LD" ]; then
  echo "wasm-ld not found (install the lld package)"
  exit 1
fi
export LD_LIBRARY_PATH="$ADAWEBPACK/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

# Stamp (D-005): vMAJOR.MINOR bYYYYMMDD-HHMM <short-sha>, Berlin time,
# trailing + when tracked sources differ from HEAD (built page excluded).
MAJOR=$(sed -n 's/.*Version_Major : constant := \([0-9]*\);.*/\1/p' src/chess.ads)
MINOR=$(sed -n 's/.*Version_Minor : constant := \([0-9]*\);.*/\1/p' src/chess.ads)
SHA=$(git rev-parse --short=7 HEAD 2>/dev/null || echo nogit)
DIRTY=""
if [ "$SHA" != nogit ] && [ -n "$(git status --porcelain --untracked-files=no -- . ':!docs/index.html' ':!docs/version.txt')" ]; then
  DIRTY="+"
fi
STAMP="v$MAJOR.$MINOR b$(TZ=Europe/Berlin date +%Y%m%d-%H%M) $SHA$DIRTY"

rm -rf obj/wasm
mkdir -p obj/wasm docs
cd obj/wasm
FLAGS="-c --target=wasm32 -O2 -gnat2022 -gnatwa -gnatwe -gnatw.X -gnatp --RTS=$RTS"
for F in ../../src/chess.ads ../../src/chess-types.ads \
         ../../src/chess-zobrist.adb ../../src/chess-random.adb \
         ../../src/chess-board.adb ../../src/chess-movegen.adb \
         ../../src/chess-notation.adb ../../src/chess-rules.adb \
         ../../src/chess-material.adb ../../src/chess-policy.adb \
         ../../src/chess-fitness.adb ../../src/chess-search.adb ../../src/chess-game.adb \
         ../../src/chess-api.adb; do
  "$CC" $FLAGS -I../../src "$F"
done
# memcpy / memmove / memset / memcmp from the AdaWebPack runtime
ar x "$RTS/adalib/libgnat.a" s-memcop.o s-memmov.o s-memset.o s-memcom.o
EXPORTS="ce_init ce_new_game ce_piece_at ce_side_to_move ce_in_check \
ce_king_square ce_fen_len ce_san ce_text_ptr ce_hash_hi ce_hash_lo ce_version \
ce_set_auto ce_toggle_run ce_running ce_tick ce_click ce_selected ce_is_target \
ce_clock ce_status ce_plies ce_view_ply ce_nav ce_last_from ce_last_to \
ce_legal_count ce_seed ce_result ce_can_claim ce_claim ce_pending_promo ce_promote \
ce_term_count ce_weight ce_weights_hash_hi ce_weights_hash_lo ce_ply_think ce_ply_auto \
ce_ply_legal ce_ply_score ce_ply_term ce_ply_cands ce_ply_cand_san ce_ply_cand_score \
ce_ply_depth ce_ply_nodes ce_ply_cand_reply ce_think_active ce_think_depth ce_think_nodes \
ce_think_best ce_think_score ce_think_reply \
ce_set_external ce_set_fixed_nodes ce_think_pending ce_think_budget ce_think_target_ms \
ce_move_code ce_play_code ce_search_start ce_search_step ce_search_limits ce_sr_count \
ce_sr_score ce_sr_exact ce_sr_reply ce_sr_depth ce_sr_nodes ce_sr_tt_hits ce_sr_set ce_sr_finish ce_nav_to \
ce_set_auto_resign ce_auto_resign ce_resign_side ce_resign ce_resign_count ce_resign_score ce_resign_auto ce_think_hard_ms ce_set_debug ce_debug ce_take_end"
set --
for E in $EXPORTS; do set -- "$@" "--export=$E"; done
"$LD" --no-entry --allow-undefined --strip-all "$@" \
  -z stack-size=1048576 --initial-memory=16777216 \
  -o chess.wasm ./*.o
cd ../..
# Every Ada symbol must be linked in: the only import allowed is the
# runtime's last-chance handler (a missing unit would otherwise link as an
# import thanks to --allow-undefined).
if command -v node >/dev/null; then
  node -e 'const m = new WebAssembly.Module(require("fs").readFileSync(process.argv[1]));
    const bad = WebAssembly.Module.imports(m).filter((i) => i.name !== "__gnat_put_exception");
    if (bad.length) { console.error("unexpected wasm imports:", bad.map((i) => i.name).join(" ")); process.exit(1); }' obj/wasm/chess.wasm
fi
python3 tools/embed.py obj/wasm/chess.wasm web/template.html docs/index.html "$STAMP"
printf '%s\n' "$STAMP" > docs/version.txt
echo "Built docs/index.html: $STAMP ($(wc -c < obj/wasm/chess.wasm) bytes of WebAssembly)"
