#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 Elle Ball
# The split-clock 68030 of the 140 and 160 projects, alone and with the 68882.
set -eu
cd "$(dirname "$0")/../.."
root=$PWD
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"
r="$root/rtl/tg68k"
f="$root/rtl/fpu"
ghdl -a --std=08 -fsynopsys "$r/TG68K_Pack.vhd" "$r/TG68K_ALU.vhd" \
    "$r/TG68K_PMMU_030.vhd" "$r/TG68KdotC_Kernel.vhd"
ghdl synth --std=08 -fsynopsys --latches --out=verilog -gSR_Read=2 -gVBR_Stackframe=2 \
    -gextAddr_Mode=2 -gMUL_Mode=2 -gDIV_Mode=2 -gBitField=2 -gBarrelShifter=2 \
    -gMUL_Hardware=1 -gDATA_WIDTH=32 -gATC_ENTRIES=8 TG68KdotC_Kernel > kernel.v
cp "$f"/ucode/ucode.*.hex .
build() {
    top=$1
    shift
    verilator --binary --timing -j 4 -DSIMULATION -DTG68K_GHDL \
        -Wno-fatal -Wno-lint -Wno-TIMESCALEMOD -Wno-UNOPTFLAT -Wno-COMBDLY -Wno-LATCH \
        -Wno-BLKANDNBLK -I"$f" -I"$f/ucode" --Mdir "$top" --top-module "$top" kernel.v \
        "$r/tg68k.v" "$r/se30_cache030.v" "$r/se30_pace030.v" "$root/rtl/pll_pb030.v" \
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
for id in 1 2 0 3; do timeout 20s tb_pb030_fpu/Vtb_pb030_fpu +clock_id=$id; done
timeout 10s tb_pb030_fpu/Vtb_pb030_fpu +nofpu
