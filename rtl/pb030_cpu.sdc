# The two-phase CPU bus crosses through request and completion toggles.
set pb030_clock [get_clocks {*|pb030_pll|*|divclk}]
if {[get_collection_size $pb030_clock] != 1} {
    post_message -type error "Expected one 68030 PowerBook PLL output clock"
} else {
    set_clock_groups -asynchronous -group $pb030_clock
}
