// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

`timescale 1ns/1ps
module tb_pb160_trace;
    reg clk = 0, cpu_clk = 0;
    always #16 clk = !clk;
    always #10 cpu_clk = !cpu_clk;
    reg reset_n = 0, de = 0, vblank_n = 0;
    reg [1:0] mode = 0;
    reg [31:0] opcode_pc = 32'h40889ad4, addr = 32'h50f02000;
    reg as_n = 1, ack = 0, io_cycle = 1, read_cycle = 1, halted = 0;
    reg [7:0] io_data = 8'h26;
    reg [24:0] debug_trap = 0;
    reg [31:0] d6 = 32'h12345678, d7 = 32'h89abcdef;
    wire [7:0] luma;
    pb160_trace #(.SAMPLE_BITS(7)) dut (
        .clk(clk), .cpu_clk(cpu_clk), .reset_n(reset_n), .mode(mode),
        .opcode_pc(opcode_pc), .halted(halted), .pmu_halt_n(1'b1),
        .debug_d6(d6), .debug_d7(d7), .debug_trap(debug_trap),
        .debug_berr_frame(64'h2039_f9000000_0145),
        .pmreq_n(1'b1), .pmack_n(1'b1), .ipl_n(3'b101), .as_n(as_n),
        .ack(ack), .io_cycle(io_cycle), .addr(addr), .read_cycle(read_cycle),
        .io_data(io_data), .disp_blank(1'b0), .scsi_irq(1'b0), .sound_irq(1'b0),
        .de(de), .vblank_n(vblank_n), .pixel(8'h6f), .luma(luma)
    );
    task automatic transfer;
        begin
            as_n = 0;
            ack = 1;
            repeat (3) @(negedge clk);
            as_n = 1;
            ack = 0;
            @(negedge clk);
        end
    endtask
    // One sample per 80 board clocks. A stretched ACK counts once.
    integer x, y;
    reg [127:0] newest;
    initial begin
        repeat (4) @(negedge clk);
        reset_n = 1;
        transfer();
        io_cycle = 0;
        addr = 32'h00001234;
        transfer();
        de = 1;
        repeat (85) @(negedge clk);
        if (luma !== 8'h6f) $fatal(1, "Off changed the pixel");
        de = 0;
        if (dut.rows[0] !== 128'h40889ad4_00001234_50f02000_26328002)
            $fatal(1, "hidden history %h", dut.rows[0]);
        mode = 1;
        opcode_pc = 32'hfffedcba;
        addr = 32'h50f10010;
        io_cycle = 1;
        read_cycle = 0;
        io_data = 8'hbe;
        transfer();
        addr = 32'h50f06000;
        as_n = 0; // outstanding, never acknowledged
        halted = 1;
        repeat (78) @(negedge clk);
        newest = 128'hfffedcba_50f06000_50f10010_beba0003;
        if (dut.rows[0] !== newest || dut.rows[1][127:96] !== 32'h40889ad4)
            $fatal(1, "live rows %h %h", dut.rows[0], dut.rows[1]);
        vblank_n = 1;
        opcode_pc = 0;
        repeat (90) @(negedge clk);
        if (dut.rows[0] !== newest) $fatal(1, "changed during active video");
        mode = 2;
        vblank_n = 0;
        repeat (100) @(negedge clk);
        if (dut.rows[0] !== newest) $fatal(1, "Hold failed");
        vblank_n = 1;
        for (y = 0; y <= 128; y = y+1) begin
            repeat (4) @(negedge clk);
            if (luma !== 8'h6f) $fatal(1, "horizontal blank changed");
            de = 1;
            for (x = 0; x < 640; x = x+1) begin
                #1;
                if (y == 128 && luma !== 8'h6f) $fatal(1, "outside overlay");
                if (y < 128 && (x%160 < 16 || x%160 >= 144) && luma !== 0)
                    $fatal(1, "bad column gap");
                if (y == 8 && x >= 16 && x < 32 &&
                    luma !== ((x >= 17 && x < 27) ? 8'hff : 8'h00))
                    $fatal(1, "F top row at x=%0d", x);
                if (y == 40 && x == 24 && luma !== 8'hff) $fatal(1, "second row 4");
                if (y == 0 && x%16 == 8 && x%160 >= 16 && x%160 < 144 &&
                    dut.line[127:124] !== newest[127-4*(8*(x/160)+(x%160)/16-1) -: 4])
                    $fatal(1, "digit order at x=%0d", x);
                @(negedge clk);
            end
            de = 0;
        end
        mode = 1;
        vblank_n = 0;
        opcode_pc = 32'h408ba0aa;
        repeat (90) @(negedge clk);
        if (dut.rows[0] !== 128'h408ba0aa_12345678_89abcdef_beba0003)
            $fatal(1, "monitor registers %h", dut.rows[0]);
        opcode_pc = 32'h408b9a14;
        repeat (90) @(negedge clk);
        if (dut.rows[0][95:32] !== 64'h12345678_89abcdef) $fatal(1, "monitor dispatch");
        opcode_pc = 32'h408bd420;
        repeat (90) @(negedge clk);
        if (dut.rows[0][95:32] !== newest[95:32]) $fatal(1, "normal address trace");
        @(negedge cpu_clk);
        opcode_pc = 32'h40801000;
        debug_trap = {1'b1, 8'h20, 16'h4e40};
        @(negedge cpu_clk);
        debug_trap = 0;
        opcode_pc = 32'h40847074;
        d6 = 32'h25f8;
        d7 = 32'h01000a00;
        @(negedge cpu_clk);
        opcode_pc = 32'h4084a468;
        @(negedge cpu_clk);
        opcode_pc = 32'h40845c64;
        d6 = 32'h74a0f10b;
        d7 = 32'h00020000;
        debug_trap = {1'b1, 8'h19, 16'hffff};
        @(negedge cpu_clk);
        debug_trap = 0;
        opcode_pc = 32'h408b9ab2;
        repeat (100) @(negedge clk);
        mode = 2;
        vblank_n = 1;
        for (y = 0; y <= 96; y++) begin
            repeat (4) @(negedge clk);
            if (y == 64 && dut.line !== 128'h4084a468_000025f8_01000a00_40847074)
                $fatal(1, "first handler %h", dut.line);
            if (y == 96 && dut.line !== 128'hee204e40_40801000_12345678_89abcdef)
                $fatal(1, "last trap %h", dut.line);
            de = 1;
            @(negedge clk);
            de = 0;
        end
        reset_n = 0;
        repeat (3) @(negedge clk);
        if (dut.captured || dut.show_history || dut.trap_row !== 0) $fatal(1, "reset snapshot");
        if (dut.rows[0] !== 0 || dut.rows[1] !== 0) $fatal(1, "reset history");
        @(negedge cpu_clk);
        reset_n = 1;
        opcode_pc = 32'h3f4e;
        debug_trap = {1'b1, 8'h02, 16'h4e71};
        @(negedge cpu_clk);
        debug_trap = 0;
        opcode_pc = 32'h40802786;
        @(negedge cpu_clk);
        if (dut.trap_row !== 128'heb022039_00003f4e_f9000000_00000145)
            $fatal(1, "unrouted bus error %h", dut.trap_row);
        opcode_pc = 32'h408026f0;
        @(negedge cpu_clk);
        opcode_pc = 32'h40802786;
        @(negedge cpu_clk);
        opcode_pc = 32'h40802310;
        @(negedge cpu_clk);
        debug_trap = {1'b1, 8'h19, 16'hffff};
        @(negedge cpu_clk);
        if (dut.trap_row !== 128'heb022039_00003f4e_f9000000_00030145)
            $fatal(1, "routed bus error %h", dut.trap_row);
        $display("PASS PB160 trace sampling, ACK, live/hold, raster, reset and bus error");
        $finish;
    end
endmodule
