// Independent clock for the 68030 and 68882. The PB bus bridge carries
// complete transactions between this clock and the 31.3344 MHz board.
`timescale 1ps/1ps
module pll_pb030 (
    input wire refclk,
    output wire outclk,
    output wire locked
);
`ifdef SIMULATION
    reg simulation_clock = 0;
    always #7576 simulation_clock = !simulation_clock;
    assign outclk = simulation_clock;
    assign locked = 1'b1;
`else
    wire reference;
    altclkctrl #(
        .clock_type("Global Clock"), .number_of_clocks(1), .intended_device_family("Cyclone V")
    ) clk_route (.inclk({3'b000, refclk}), .clkselect(2'b00), .ena(1'b1), .outclk(reference));
    altera_pll #(
        .fractional_vco_multiplier("false"), .reference_clock_frequency("50.0 MHz"),
        .operation_mode("normal"), .number_of_clocks(1), .output_clock_frequency0("66.000000 MHz"),
        .phase_shift0("0 ps"), .duty_cycle0(50), .pll_type("General"), .pll_subtype("General")
    ) pll (.refclk(reference), .rst(1'b0), .outclk(outclk), .locked(locked), .fbclk(1'b0), .fboutclk());
`endif
endmodule
