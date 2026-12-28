# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 Elle Ball
# Sourced by the 68030 benches with $root and $cpu set, in the folder they
# build in. Sets $cpu_flags and $cpu_files, for paths without spaces.
if [ "$cpu" = mc68030 ]; then
    c="$root/rtl/cpu"
    cp "$c/mc68030/rom/mc68030_decode.memh" "$c/mc68030/rom/mc68030_ucode.memh" .
    cpu_flags=-DPB030_MC68030
    cpu_files="$c/mc68030/mc68030_pkg.sv $c/mc68030/mc68030_ucode_rom.sv
        $c/mc68030/mc68030_pipe_au.sv $c/mc68030/mc68030_regfile.sv
        $c/mc68030/mc68030_eu.sv $c/mc68030/mc68030_pmmu.sv
        $c/mc68030/mc68030_cache_biu.sv $c/mc68030_top_trace.sv
        $root/rtl/pb030_mc68030.sv"
else
    r="$root/rtl/tg68k"
    ghdl -a --std=08 -fsynopsys "$r/TG68K_Pack.vhd" "$r/TG68K_ALU.vhd" \
        "$r/TG68K_PMMU_030.vhd" "$r/TG68KdotC_Kernel.vhd" 2> ghdl.log ||
        { cat ghdl.log; exit 1; }
    ghdl synth --std=08 -fsynopsys --latches --out=verilog -gSR_Read=2 -gVBR_Stackframe=2 \
        -gextAddr_Mode=2 -gMUL_Mode=2 -gDIV_Mode=2 -gBitField=2 -gBarrelShifter=2 \
        -gMUL_Hardware=1 -gDATA_WIDTH=32 -gATC_ENTRIES=8 TG68KdotC_Kernel > kernel.v 2> ghdl.log ||
        { cat ghdl.log; exit 1; }
    cpu_flags=-DTG68K_GHDL
    cpu_files="kernel.v $r/tg68k.v $r/se30_cache030.v $r/se30_pace030.v"
fi
