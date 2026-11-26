#!/bin/sh
# Native smoke test and perft (contracts on, warnings are errors). Run from a fresh
# clone with GNAT 12.3 and gprbuild on the PATH.
set -e
cd "$(dirname "$0")"
gprbuild -q -p -P tests/tests.gpr "$@"
./obj/tests/smoke
./obj/tests/perft
