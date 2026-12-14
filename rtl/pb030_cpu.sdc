# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 Elle Ball

# The two-phase CPU bus crosses through request and completion toggles.
set pb030_clock [get_clocks {*|pb030_pll|*|divclk}]
# Keep both 160 outputs in the same group. All 50 <-> 25 MHz paths are timed.
set pb030_outputs [expr {[get_current_revision] eq "MacPowerBook160" ? 2 : 1}]
if {[get_collection_size $pb030_clock] != $pb030_outputs} {
    post_message -type error "Expected $pb030_outputs PowerBook PLL output clock(s)"
} else {
    set_clock_groups -asynchronous -group $pb030_clock
}
