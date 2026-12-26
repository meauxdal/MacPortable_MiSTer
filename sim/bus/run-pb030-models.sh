#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 Elle Ball
# The 68030 PowerBooks on their real ROM and PMU firmware: the 140, 145, 145B
# and 170 with PB140_DIR, or the 160, 165 and 180 with PB160_DIR.
#
#   PB140_DIR=/path/to/MacPowerBook140 sh sim/bus/run-pb030-models.sh
#   PB160_DIR=/path/to/MacPowerBook160 sh sim/bus/run-pb030-models.sh
#   PB140_DIR=... sh sim/bus/run-pb030-models.sh +boot +ms=5000
#   QUICK=1 PB140_DIR=... sh sim/bus/run-pb030-models.sh +boot +ms=1000
#
# CPU=mc68030 runs Bender's 68030 instead of the TG68K.
# Run from Linux or WSL. +boot takes minutes. QUICK=1 cuts the ROM's checksum,
# RAM tests and chime short. Set WORK to keep the build.
set -eu
cpu=${CPU:-tg68k}
cd "$(dirname "$0")/../.."
root=$PWD
if [ -n "${PB160_DIR:-}" ]; then
    dir=$PB160_DIR models="5 6 7" family="-DNIAGARA -DMAC_POWERBOOK_030 -DMAC_POWERBOOK_160"
else
    dir=$PB140_DIR models="1 2 3 4" family=
fi
keep=${WORK:-}
work=${WORK:-$(mktemp -d)}
[ -n "$keep" ] || trap 'rm -rf "$work"' EXIT
mkdir -p "$work"
cd "$work"
R="$root/rtl"
case "${QUICK:-0} $* " in
    1*" +boot "*) python3 "$root/sim/bus/pb030_quick_rom.py" "$dir/boot0.rom" rom.hex ;;
    *" +boot "*) od -An -v -tx1 -w2 "$dir/boot0.rom" | tr -d ' ' > rom.hex ;;
    *) python3 "$root/sim/bus/pb030_models_rom.py" "$dir/boot0.rom" rom.hex ;;
esac
od -An -v -tx1 -w1 "$dir/boot2.rom" > pmu.hex
cp "$R"/fpu/ucode/ucode.*.hex .
. "$root/sim/bus/pb030-cpu.sh"
verilator --binary --timing -j 0 -O3 -MAKEFLAGS "OPT_FAST=-O2" --x-assign fast --x-initial fast -DSIMULATION $cpu_flags $family \
    --noassert -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD -Wno-PINMISSING -Wno-MULTIDRIVEN \
    -Wno-UNOPTFLAT -Wno-COMBDLY -Wno-INITIALDLY -Wno-LATCH -Wno-BLKANDNBLK \
    --timescale-override 1ps/1ps --top-module tb_pb030_models --Mdir obj -o tb \
    -I"$root" -I"$R" -I"$R/pmu" -I"$R/fpu" -I"$R/fpu/ucode" $cpu_files "$R/pll_pb030.v" \
    "$root/sim/bus/tb_pb030_models.sv" "$R/adb_bus.sv" "$R/se30_via.v" "$R/se30_rtc.v" \
    "$R/pmu/m740.sv" "$R/pmu/m50753.sv" "$R/pmu/pb030_pmu.sv" \
    $(ls "$R"/pb030_*.sv | grep -v pb030_mc68030) \
    "$R/pb140_trace.sv" "$R/pb160_trace.sv" "$R/trace_hex_glyph.sv" "$R/easc.sv" "$R/rate_enable.sv" \
    "$R/fpu/se30_fpu.v" "$R/fpu/se30_fpu_apu.v" "$R/fpu/se30_fpu_cond.v" "$R/fpu/se30_fpu_unpack.v" \
    > build.log 2>&1 || { grep '%Error' build.log; exit 1; }
result=0
pids=
for model in $models; do
    ./obj/tb +model=$model "$@" > model$model.log 2>&1 &
    pids="$pids $!"
done
for pid in $pids; do wait "$pid" || result=1; done
for model in $models; do grep -v '^- ' model$model.log; done
exit $result
