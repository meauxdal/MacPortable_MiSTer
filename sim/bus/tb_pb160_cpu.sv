// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

`timescale 1ps/1ps
module tb_pb160_cpu;
    wire fast, kernel;
    pll_pb030 pll (.refclk(1'b0), .outclk(fast), .kernel_clk(kernel), .locked());
    reg board = 0, reset_n = 0, halt_n = 1, econo = 0;
    always #15957 board = !board;

    wire [31:0] addr, wdata;
    reg [31:0] rdata;
    wire as_n, rd, halted;
    wire [31:0] opcode_pc, debug_d6, debug_d7;
    pb030_cpu #(.SPLIT_CLOCK(1), .WITH_FPU(0)) dut (
        .clk(board), .fast_clk(fast), .kernel_clk(kernel), .clock_id({1'b0, !econo}),
        .opcode_pc(opcode_pc), .halted(halted),
        .debug_d6(debug_d6), .debug_d7(debug_d7),
        .fpu_present(1'b0), .reset_n(reset_n), .halt_n(halt_n),
        .addr(addr), .as_n(as_n), .ds_n(), .read_cycle(rd), .fc(), .size(),
        .wdata(wdata), .rdata(rdata), .dsack_n(as_n ? 2'b11 : 2'b00),
        .berr(1'b0), .ipl_n(3'd7), .cache_disable(1'b0), .peripheral_reset_n()
    );

    // Set D6/D7, then MOVEQ #42,D0 / MOVE.L D0,($2000).W / BRA.S *
    always @* case (addr[31:2])
        0: rdata = 32'h00008000;
        1: rdata = 32'h00001000;
        'h400: rdata = 32'h7c347e81;
        'h401: rdata = 32'h702a21c0;
        'h402: rdata = 32'h200060fe;
        default: rdata = 32'h4e714e71;
    endcase
    integer writes = 0, edges = 0, starts = 0;
    reg prev = 0;
    always @(posedge board) if (!as_n && !rd) begin
        if (addr !== 'h2000 || wdata !== 42) $fatal(1, "write %h=%h", addr, wdata);
        writes <= writes + 1;
    end
    always @(posedge dut.clk_k) edges <= edges + 1;
    always @(posedge fast) begin
        if (dut.phi2 !== prev || (dut.phi1 && dut.phi2)) $fatal(1, "broken phase pair");
        prev <= dut.phi1;
        if (dut.phi1) starts <= starts + 1;
    end
    always @(negedge fast) if (edges != starts) $fatal(1, "kernel/phi1 mismatch");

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
        econo = 1;
        halt_n = 1;
        check_rate(15625,9792);
        if (writes != 1) $fatal(1, "expected one Econo write, got %d", writes);
        reset_n = 0;
        econo = 0;
        check_rate(64,64);
        reset_n = 1;
        check_rate(1024,1024);
        if (writes != 2) $fatal(1, "expected second write at full speed");
        if (halted || opcode_pc !== 32'h100a) $fatal(1, "BRA loop PC %h halted=%b", opcode_pc, halted);
        if (debug_d6 !== 32'h34 || debug_d7 !== 32'hffffff81)
            $fatal(1, "D6/D7 trace %h %h", debug_d6, debug_d7);
        $display("PASS PB160 split clock, HALT, Econo and reset program");
        $finish;
    end
endmodule
