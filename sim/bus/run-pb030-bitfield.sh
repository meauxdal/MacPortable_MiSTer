#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 Elle Ball
# Memory bit fields on Bender's 68030 against a model, down to the bytes
# accessed. UCODE=<file> tries other microcode. Extra arguments replace the
# usual runs, for example "7 fault" (see pb030_bitfield.py).
set -eu
cpu=mc68030
ucode=${UCODE:+$(realpath "$UCODE")}
cd "$(dirname "$0")/../.."
root=$PWD
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"
. "$root/sim/bus/pb030-cpu.sh"
[ -z "$ucode" ] || cp "$ucode" mc68030_ucode_prefetch.memh
verilator --binary --timing -j 0 -O3 -DSIMULATION $cpu_flags -Wno-fatal -Wno-lint \
    -Wno-TIMESCALEMOD -Wno-UNOPTFLAT -Wno-COMBDLY -Wno-LATCH -Wno-BLKANDNBLK \
    --Mdir obj --top-module tb_pb030_bitfield $cpu_files "$root/rtl/pll_pb030.v" \
    "$root/rtl/pb030_cpu.sv" "$root/sim/bus/tb_pb030_bitfield.sv" > build.log 2>&1 ||
    { grep '%Error' build.log; exit 1; }
check() { python3 "$root/sim/bus/pb030_bitfield.py" obj/Vtb_pb030_bitfield "$@"; }
if [ $# -gt 0 ]; then check "$@"; exit; fi
check 1
check 2 cache
