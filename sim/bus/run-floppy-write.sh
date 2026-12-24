#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 Elle Ball
# The OSD's Floppy Write option at the drives. Run from Linux or WSL.
set -eu
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
trap 'rm -f "$work/tb"; rmdir "$work"' EXIT
iverilog -g2012 -I. -Irtl -s tb_floppy_write -o "$work/tb" \
    rtl/portable_floppy.sv rtl/se30_swim.v rtl/se30_fdhd.v rtl/se30_flp_*.v \
    sim/bus/tb_floppy_write.sv
vvp "$work/tb"
