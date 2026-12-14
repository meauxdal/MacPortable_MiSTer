#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 Elle Ball
set -eu
cd "$(dirname "$0")/../.."
root=$PWD
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"
r="$root/rtl/tg68k"
ghdl -a --std=08 -fsynopsys "$r/TG68K_Pack.vhd" "$r/TG68K_ALU.vhd" \
    "$r/TG68K_PMMU_030.vhd" "$r/TG68KdotC_Kernel.vhd"
ghdl synth --std=08 -fsynopsys --latches --out=verilog -gSR_Read=2 -gVBR_Stackframe=2 \
    -gextAddr_Mode=2 -gMUL_Mode=2 -gDIV_Mode=2 -gBitField=2 -gBarrelShifter=2 \
    -gMUL_Hardware=1 -gDATA_WIDTH=32 -gATC_ENTRIES=8 TG68KdotC_Kernel > kernel.v
verilator --binary --timing -j 2 -DSIMULATION -DMAC_POWERBOOK_160 -DTG68K_GHDL \
    -Wno-fatal -Wno-lint -Wno-TIMESCALEMOD -Wno-UNOPTFLAT -Wno-COMBDLY -Wno-LATCH \
    -Wno-BLKANDNBLK --top-module tb_pb160_cpu kernel.v "$r/tg68k.v" \
    "$r/se30_cache030.v" "$r/se30_pace030.v" "$root/rtl/pll_pb030.v" \
    "$root/rtl/pb030_cpu.sv" "$root/sim/bus/tb_pb160_cpu.sv"
timeout 10s obj_dir/Vtb_pb160_cpu
