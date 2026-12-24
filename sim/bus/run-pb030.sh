#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 Elle Ball
# Focused PowerBook bus and external-video checks. Run from Linux or WSL.
set -eu
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
trap 'rm -f "$work/bus" "$work/vsc" "$work/trace"; rmdir "$work"' EXIT
iverilog -g2012 -I. -s tb_pb030_bus -o "$work/bus" \
    rtl/pb030_bus.sv rtl/pb030_memory.sv rtl/pb030_models.sv rtl/pb030_vsc_regs.sv sim/bus/tb_pb030_bus.sv
vvp "$work/bus"
iverilog -g2012 -I. -s tb_pb030_vsc -o "$work/vsc" \
    rtl/pb030_vsc_scanout.sv rtl/pb030_vsc_regs.sv sim/bus/tb_pb030_vsc.sv
vvp "$work/vsc"
iverilog -g2012 -I. -s tb_pb160_trace -o "$work/trace" \
    rtl/pb160_trace.sv rtl/trace_hex_glyph.sv sim/video/tb_pb160_trace.sv
vvp "$work/trace"
