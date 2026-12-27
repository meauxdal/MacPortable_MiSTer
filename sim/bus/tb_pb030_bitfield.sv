// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

// Memory for pb030_bitfield.py's program. Prints each data cycle in the
// operand buffers, then the buffers and results for the script to check.
`timescale 1ps/1ps
module tb_pb030_bitfield;
    wire fast, kernel;
    pll_pb030 pll (.refclk(1'b0), .outclk(fast), .kernel_clk(kernel), .locked());
    reg board = 0, reset_n = 0;
    always #15957 board = !board;

    wire [31:0] addr, wdata, opcode_pc;
    wire [2:0] fc;
    wire [1:0] size;
    wire as_n, rd, halted;
    reg [7:0] mem [0:1048575];
    wire [19:0] a = addr[19:0];
    wire buffer = a[19:18] == 2'b10 && fc == 3'd5;  // $80000-$BFFFF

    // Of every four 32-byte buffers, two are on a 32-bit port, one on a
    // 16-bit port and one on an 8-bit port.
    wire word = buffer && a[6:5] == 2, narrow = buffer && a[6:5] == 3;
    wire [19:0] base = narrow ? a : word ? {a[19:1], 1'b0} : {a[19:2], 2'b00};
    wire [31:0] rdata = {mem[base], mem[base + 20'd1], mem[base + 20'd2], mem[base + 20'd3]};
    wire [1:0] port = narrow ? 2'b10 : word ? 2'b01 : 2'b00;

    // +fault: the first cycle at some addresses ends in a bus error.
    reg faulted [0:1048575];
    reg fault = 0, was = 1;
    reg faults = 0;
    pb030_cpu #(.SPLIT_CLOCK(1), .CLOCK_33(0), .WITH_FPU(0)) dut (
        .clk(board), .fast_clk(fast), .kernel_clk(kernel), .clock_id(2'd1),
        .opcode_pc(opcode_pc), .halted(halted),
        .debug_d6(), .debug_d7(), .debug_trap(), .debug_berr_frame(),
        .fpu_present(1'b0), .reset_n(reset_n), .halt_n(1'b1),
        .addr(addr), .as_n(as_n), .ds_n(), .read_cycle(rd), .fc(fc), .size(size),
        .wdata(wdata), .rdata(rdata), .dsack_n(as_n || was || fault ? 2'b11 : port),
        .berr(fault && !as_n), .ipl_n(3'd7), .cache_disable(1'b0), .peripheral_reset_n()
    );

    integer i, count, clocks = 0;
    reg [1023:0] program_file;
    wire [2:0] bytes = size == 0 ? 3'd4 : {1'b0, size};
    wire [2:0] room = narrow ? 3'd1 : word ? 3'd2 - a[0] : 3'd4 - a[1:0];
    always @(posedge board) begin
        was <= as_n;
        clocks <= clocks + 1;
        if (as_n) fault <= 0;
        else if (was) begin
            if (buffer) $display("%s %h %0d", rd ? "R" : "W", a, bytes);
            if (faults && buffer && !faulted[a] && (a[4:0] * 5 + a[9:5]) % 7 == 0) begin
                fault <= 1;
                faulted[a] <= 1;
            end
        end else if (!rd && !fault) begin
            for (i = 0; i < bytes && i < room; i = i + 1)
                mem[a + i[19:0]] <= wdata[31 - 8 * ((a - base + i) & 3) -: 8];
            if (a == 20'hff000) begin
                for (i = 'h80000; i < 'h80000 + 32 * count; i = i + 4)
                    $display("M %h%h%h%h", mem[i], mem[i+1], mem[i+2], mem[i+3]);
                for (i = 'hc0000; i < 'hc0000 + 8 * count; i = i + 4)
                    $display("D %h%h%h%h", mem[i], mem[i+1], mem[i+2], mem[i+3]);
                $finish;
            end
        end
        if (halted || clocks > 20000000) $fatal(1, "stopped at PC %h, bus %h", opcode_pc, addr);
    end
    initial begin
        if (!$value$plusargs("program=%s", program_file)) $fatal(1, "+program needed");
        if (!$value$plusargs("count=%d", count)) $fatal(1, "+count needed");
        faults = $test$plusargs("fault") != 0;
        for (i = 0; i < 1048576; i = i + 1) begin mem[i] = 0; faulted[i] = 0; end
        $readmemh(program_file, mem);
        repeat (64) @(negedge kernel);
        reset_n = 1;
    end
endmodule
