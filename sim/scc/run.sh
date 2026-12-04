#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
trap 'rm -f "$work/scc"; rmdir "$work"' EXIT
# -i leaves the unrelated data-controller peripherals uninstantiated.
iverilog -g2012 -i -s tb_scc -o "$work/scc" \
	rtl/addrDecoder.v rtl/dataController_top.sv rtl/scc.v \
	rtl/uart/rxuart.v rtl/uart/txuart.v sim/scc/tb_scc.sv
vvp "$work/scc"
