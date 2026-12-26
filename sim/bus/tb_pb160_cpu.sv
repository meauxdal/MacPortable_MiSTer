// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

`timescale 1ps/1ps
module tb_pb160_cpu;
    // As pll_pb030.v picks its frequencies. It must come first.
`ifdef PB030_33MHZ
    localparam CLOCK_33 = 1;
`else
    localparam CLOCK_33 = 0;
`endif
    localparam FULL = CLOCK_33 ? 20625 : 15625;
    localparam [1:0] FULL_ID = CLOCK_33 ? 2 : 1;
    wire fast, kernel;
    pll_pb030 pll (.refclk(1'b0), .outclk(fast), .kernel_clk(kernel), .locked());
    reg board = 0, reset_n = 0, halt_n = 1;
    reg [1:0] clock_id = FULL_ID;
    always #15957 board = !board;

    wire [31:0] addr, wdata;
    reg [31:0] rdata;
    wire as_n, rd, halted;
    wire [31:0] opcode_pc, debug_d6, debug_d7;
    wire [24:0] debug_trap;
    wire [63:0] debug_berr_frame;
    reg [63:0] fault_sample;
    reg [56:0] trap_sample = 0;
    reg test_trap = 0, test_fault = 0;
    wire fault = test_fault && !as_n && rd && addr == 32'hf9000000;
    always @(posedge fast) if (debug_trap[24]) begin
        trap_sample <= {debug_trap, opcode_pc};
        if (debug_trap[23:16] == 2) fault_sample <= debug_berr_frame;
    end
    pb030_cpu #(.SPLIT_CLOCK(1), .CLOCK_33(CLOCK_33), .WITH_FPU(0)) dut (
        .clk(board), .fast_clk(fast), .kernel_clk(kernel), .clock_id(clock_id),
        .opcode_pc(opcode_pc), .halted(halted),
        .debug_d6(debug_d6), .debug_d7(debug_d7), .debug_trap(debug_trap),
        .debug_berr_frame(debug_berr_frame),
        .fpu_present(1'b0), .reset_n(reset_n), .halt_n(halt_n),
        .addr(addr), .as_n(as_n), .ds_n(), .read_cycle(rd), .fc(), .size(),
        .wdata(wdata), .rdata(rdata), .dsack_n(as_n || fault ? 2'b11 : 2'b00),
        .berr(fault), .ipl_n(3'd7), .cache_disable(1'b0), .peripheral_reset_n()
    );

    // Set D6/D7, then MOVEQ #42,D0 / MOVE.L D0,($2000).W / BRA.S *
    always @* case (addr[31:2])
        0: rdata = 32'h00008000;
        1: rdata = 32'h00001000;
        2: rdata = 32'h0000100c;
        'h400: rdata = test_fault ? 32'h2039f900 : 32'h7c347e81;
        'h401: rdata = test_fault ? 32'h00004e71 : 32'h702a21c0;
        'h402: rdata = test_trap ? 32'h20004e40 : 32'h200060fe;
        'h20: rdata = 32'h0000100c; // TRAP #0 vector
        'h403: rdata = 32'h60fe4e71;
        default: rdata = 32'h4e714e71;
    endcase
    integer writes = 0, edges = 0, starts = 0;
    reg prev = 0;
    always @(posedge board) if (!as_n && !rd) begin
        if (addr == 'h2000 && wdata == 42) writes <= writes + 1;
        else if (!test_trap || addr < (test_fault ? 'h7fa4 : 'h7ff8) || addr >= 'h8000)
            $fatal(1, "write %h=%h", addr, wdata);
    end
    always @(posedge dut.clk_k) edges <= edges + 1;
    always @(posedge fast) begin
        if (dut.phi2 !== prev || (dut.phi1 && dut.phi2)) $fatal(1, "broken phase pair");
        prev <= dut.phi1;
        if (dut.phi1) starts <= starts + 1;
    end
    always @(negedge fast) if (edges != starts) $fatal(1, "kernel/phi1 mismatch");
`ifdef PB030_MC68030
    // Two fast clocks for each kernel clock, the first on its rising edge.
    integer fast_edges = 0;
    always @(posedge dut.clk_f) fast_edges <= fast_edges + 1;
    always @(negedge fast) if (fast_edges != 2 * edges - kernel * (dut.phi2 === 1'b1))
        $fatal(1, "%d fast clocks for %d", fast_edges, edges);
`endif

    task automatic check_rate(input integer cycles, expected);
        integer base;
        begin
            repeat (8) @(negedge kernel);
            base = edges;
            repeat (cycles) @(negedge kernel);
            if (edges-base != expected) $fatal(1, "expected %d edges, got %d", expected, edges-base);
        end
    endtask
    initial begin
        check_rate(64,64);
        reset_n = 1;
        repeat (15) @(negedge kernel);
        halt_n = 0;
        check_rate(32,0);
        clock_id = 0;
        halt_n = 1;
        check_rate(FULL,9792);
        clock_id = 3;  // the 140's Econo speed
        check_rate(FULL,4896);
        if (writes != 1) $fatal(1, "expected one Econo write, got %d", writes);
        if (halted || opcode_pc !== 32'h100a) $fatal(1, "Econo BRA PC %h", opcode_pc);
        reset_n = 0;
        test_trap = 1;
        clock_id = 1;
        check_rate(FULL,15625);
        clock_id = FULL_ID;
        check_rate(64,64);
        reset_n = 1;
        check_rate(1024,1024);
        if (writes != 2) $fatal(1, "expected second write at full speed");
        if (halted || opcode_pc !== 32'h100c) $fatal(1, "BRA loop PC %h halted=%b", opcode_pc, halted);
        if (trap_sample !== {1'b1, 8'h20, 16'h4e40, 32'h100a})
            $fatal(1, "TRAP #0 sample %h", trap_sample);
        if (debug_d6 !== 32'h34 || debug_d7 !== 32'hffffff81)
            $fatal(1, "D6/D7 trace %h %h", debug_d6, debug_d7);
        // MOVE.L ($F9000000).L,D0 followed by NOP. The live opcode
        // can already be the NOP when the kernel takes vector 2.
        reset_n = 0;
        test_fault = 1;
        check_rate(64,64);
        reset_n = 1;
        check_rate(1024,1024);
        if (halted || opcode_pc !== 32'h100c || trap_sample[56:48] !== 9'h102 ||
            trap_sample[31:0] !== 32'h1000 || fault_sample !== 64'h2039_f9000000_0145)
            $fatal(1, "bus error trap %h frame %h PC %h", trap_sample, fault_sample, opcode_pc);
        $display("PASS PB160 split clock, HALT, Econo, TRAP and bus error frame");
        $finish;
    end
endmodule
