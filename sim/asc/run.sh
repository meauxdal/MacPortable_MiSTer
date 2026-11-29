#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
trap 'rm -f "$work/asc"; rmdir "$work"' EXIT
# -i leaves unrelated data-controller peripherals uninstantiated.
iverilog -g2012 -i -s tb_asc -o "$work/asc" \
	rtl/addrDecoder.v rtl/dataController_top.sv rtl/portableASC.sv rtl/cd_mix.v sim/asc/tb_asc.sv
vvp "$work/asc"
