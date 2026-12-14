#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 Elle Ball
set -eu
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
trap 'rm -f "$work/asc"; rmdir "$work"' EXIT
# -i leaves unrelated data-controller peripherals uninstantiated.
iverilog -g2012 -i -s tb_asc -o "$work/asc" \
	rtl/addrDecoder.v rtl/dataController_top.sv rtl/se30_asc.v sim/asc/tb_asc.sv
vvp "$work/asc"
