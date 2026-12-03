#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
trap 'rm -f "$work/bus"; rmdir "$work"' EXIT
iverilog -g2012 -Irtl -s tb_memory_slot -o "$work/bus" \
	rtl/addrDecoder.v rtl/addrController_top.v sim/bus/tb_memory_slot.sv
vvp "$work/bus"
