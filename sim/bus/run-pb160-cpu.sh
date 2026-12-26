#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 Elle Ball
# The split-clock 68030 of the 140 and 160 projects, alone and with the 68882.
# CPU=mc68030 runs Bender's instead of the TG68K, CLOCK33=1 as the 160 project
# does, from 66 and 33 MHz.
set -eu
cpu=${CPU:-tg68k}
cd "$(dirname "$0")/../.."
root=$PWD
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"
f="$root/rtl/fpu"
. "$root/sim/bus/pb030-cpu.sh"
[ "${CLOCK33:-0}" = 0 ] || cpu_flags="$cpu_flags -DMAC_POWERBOOK_030 -DMAC_POWERBOOK_160"
cp "$f"/ucode/ucode.*.hex .
build() {
    top=$1
    shift
    verilator --binary --timing -j 4 -DSIMULATION $cpu_flags \
        -Wno-fatal -Wno-lint -Wno-TIMESCALEMOD -Wno-UNOPTFLAT -Wno-COMBDLY -Wno-LATCH \
        -Wno-BLKANDNBLK -I"$f" -I"$f/ucode" --Mdir "$top" --top-module "$top" $cpu_files \
        "$root/rtl/pll_pb030.v" \
        "$root/rtl/pb030_cpu.sv" "$@" "$root/sim/bus/$top.sv" > "$top.log" 2>&1 ||
        { grep '%Error' "$top.log"; exit 1; }
}
build tb_pb160_cpu &
first=$!
build tb_pb030_fpu "$f/se30_fpu.v" "$f/se30_fpu_apu.v" "$f/se30_fpu_cond.v" "$f/se30_fpu_unpack.v" &
second=$!
wait $first
wait $second
timeout 10s tb_pb160_cpu/Vtb_pb160_cpu
fpu=tb_pb030_fpu/Vtb_pb030_fpu
pids=
start() { timeout 60s $fpu "$@" & pids="$pids $!"; }
for id in 1 2 0 3; do start +clock_id=$id; done
start +nofpu
for seed in 1 10001 20001 30001; do start +stress +seed=$seed; done
result=0
for pid in $pids; do wait "$pid" || result=1; done
exit $result
