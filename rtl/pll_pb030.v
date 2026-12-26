// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

// Independent clock for the 68030 and 68882. The PB bus bridge carries
// complete transactions between this clock and the 31.3344 MHz board.
`timescale 1ps/1ps
// Only the retired all-model build takes a single 66 MHz clock. The 140
// and 160 projects take 50 MHz and a 25 MHz kernel clock. With Bender's
// 68030 the 160 project takes 66 and 33 MHz.
`ifdef MAC_POWERBOOK_030
`ifndef MAC_POWERBOOK_160
`define PB030_66MHZ
`elsif PB030_MC68030
`define PB030_33MHZ
`endif
`endif
module pll_pb030 (
    input wire refclk,
    output wire outclk,
    output wire kernel_clk,
    output wire locked
);
`ifdef SIMULATION
    reg simulation_clock = 0;
`ifndef PB030_66MHZ
    // Both PLL outputs rise together, first after half a fast clock.
`ifdef PB030_33MHZ
    localparam HALF = 7576;
`else
    localparam HALF = 10000;
`endif
    reg simulation_kernel = 0;
    always #HALF simulation_clock = !simulation_clock;
    initial begin
        #HALF simulation_kernel = 1;
        forever #(2 * HALF) simulation_kernel = !simulation_kernel;
    end
    assign kernel_clk = simulation_kernel;
`else
    always #7576 simulation_clock = !simulation_clock;
    assign kernel_clk = 1'b0;
`endif
    assign outclk = simulation_clock;
    assign locked = 1'b1;
`else
    wire reference;
    altclkctrl #(
        .clock_type("Global Clock"), .number_of_clocks(1), .intended_device_family("Cyclone V")
    ) clk_route (.inclk({3'b000, refclk}), .clkselect(2'b00), .ena(1'b1), .outclk(reference));
`ifndef PB030_66MHZ
    wire [1:0] clocks;
    assign {kernel_clk, outclk} = clocks;
`else
    wire clocks;
    assign outclk = clocks;
    assign kernel_clk = 1'b0;
`endif
    altera_pll #(
        .fractional_vco_multiplier("false"), .reference_clock_frequency("50.0 MHz"),
        .operation_mode("normal"),
`ifndef PB030_66MHZ
`ifdef PB030_33MHZ
        .number_of_clocks(2), .output_clock_frequency0("66.000000 MHz"),
        .output_clock_frequency1("33.000000 MHz"), .phase_shift1("0 ps"), .duty_cycle1(50),
`else
        .number_of_clocks(2), .output_clock_frequency0("50.000000 MHz"),
        .output_clock_frequency1("25.000000 MHz"), .phase_shift1("0 ps"), .duty_cycle1(50),
`endif
`else
        .number_of_clocks(1), .output_clock_frequency0("66.000000 MHz"),
`endif
        .phase_shift0("0 ps"), .duty_cycle0(50), .pll_type("General"), .pll_subtype("General")
    ) pll (.refclk(reference), .rst(1'b0), .outclk(clocks), .locked(locked), .fbclk(1'b0), .fboutclk());
`endif
endmodule
