#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 Elle Ball
# Run in Linux or WSL with the local PMU v2 binary, or PMU v3 binary and +v3.
set -eu
repo=$(cd "$(dirname "$0")/../.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/pb140-board.XXXXXXXX")
echo "PMU test logs: $work"
python3 "$repo/sim/pmu/rom2hex.py" "$1" "$work/pmu.hex"
shift
pmu="$repo/rtl/pmu"
timeout 25s verilator --binary --timing -j 2 -Wno-fatal -I"$pmu" \
    --top-module tb_pb140_pmu --Mdir "$work/obj" \
    "$pmu/m740.sv" "$pmu/m50753.sv" "$pmu/pb030_pmu.sv" \
    "$repo/rtl/pb030_misc_glu.sv" "$repo/sim/pmu/tb_pb140_pmu.sv" \
    >"$work/build.log" 2>&1
cd "$work"
result=0
timeout 10s ./obj/Vtb_pb140_pmu +rom=pmu.hex "$@" >sim.log 2>&1 || result=$?
cat sim.log
exit "$result"
