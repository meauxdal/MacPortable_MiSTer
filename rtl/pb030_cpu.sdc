# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 Elle Ball

# The two-phase CPU bus crosses through request and completion toggles.
set pb030_clock [get_clocks {*|pb030_pll|*|divclk}]
# Keep both outputs in the same group. All 50 <-> 25 MHz paths are timed.
set pb030_outputs 2
if {[get_collection_size $pb030_clock] != $pb030_outputs} {
    post_message -type error "Expected $pb030_outputs PowerBook PLL output clock(s)"
} else {
    set_clock_groups -asynchronous -group $pb030_clock
}

# The 68882 arithmetic unit completes one microinstruction every two 50 MHz
# clocks. All but the microcode address and its reads change only on its
# enable, every second clock, so their paths have both. As on the 25 MHz IIci.
set fpu_apu [get_keepers -nowarn {*|se30_fpu_apu:apu|*}]
if {[get_collection_size $fpu_apu] > 0} {
    set fpu_p0 [get_keepers {*|se30_fpu_apu:apu|altsyncram:urom_rtl_0|* *|se30_fpu_apu:apu|altsyncram:entry_rtl_0|* *|se30_fpu_apu:apu|ua[*] *|se30_fpu_apu:apu|abort_l}]
    set fpu_apu1 [remove_from_collection $fpu_apu $fpu_p0]
    set_multicycle_path -setup -end 2 -from $fpu_apu1 -to $fpu_apu1
    set_multicycle_path -hold -end 1 -from $fpu_apu1 -to $fpu_apu1
}
