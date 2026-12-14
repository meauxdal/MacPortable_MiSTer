#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 Elle Ball
set -eu
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
trap 'rm -f "$work/test"; rmdir "$work"' EXIT
for portable in 0 1; do
    iverilog -g2012 -s tb_mac_raw_firmware -Ptb_mac_raw_firmware.PORTABLE="$portable" \
        -o "$work/test" rtl/pb030_firmware.sv sim/bus/tb_mac_raw_firmware.sv
    timeout 30s vvp "$work/test"
done
