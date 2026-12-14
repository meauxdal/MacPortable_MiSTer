#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 Elle Ball
set -eu
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
trap 'rm -f "$work/scc"; rmdir "$work"' EXIT
# -i leaves the unrelated data-controller peripherals uninstantiated.
iverilog -g2012 -i -s tb_scc -o "$work/scc" \
	rtl/addrDecoder.v rtl/dataController_top.sv \
	rtl/se30_scc.v rtl/se30_scc_chan.v sim/scc/tb_scc.sv
vvp "$work/scc"
