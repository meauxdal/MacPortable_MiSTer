// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

// The 68882 beside the split-clock 68030, as in the PowerBook 170.
// +clock_id picks 25 MHz (1), 15.6672 MHz (0) or 7.8336 MHz (3). +nofpu
// leaves the 68882 out, as in the 140 and 145: the first F-line
// instruction must then take vector 11.
`timescale 1ps/1ps
module tb_pb030_fpu;
    wire fast, kernel;
    pll_pb030 pll (.refclk(1'b0), .outclk(fast), .kernel_clk(kernel), .locked());
    reg board = 0, reset_n = 0;
    always #15957 board = !board;
    reg [1:0] clock_id = 1;
    reg fpu_present = 1;
    integer id;

    wire [31:0] addr, wdata;
    wire as_n, rd, halted;
    wire [1:0] size;
    reg [31:0] mem [0:8191], rdata;
    reg [2:0] delay = 0;
    reg ack = 0;
    pb030_cpu #(.SPLIT_CLOCK(1), .WITH_FPU(1)) dut (
        .clk(board), .fast_clk(fast), .kernel_clk(kernel), .clock_id(clock_id),
        .opcode_pc(), .halted(halted), .debug_d6(), .debug_d7(), .debug_trap(),
        .debug_berr_frame(), .fpu_present(fpu_present), .reset_n(reset_n), .halt_n(1'b1),
        .addr(addr), .as_n(as_n), .ds_n(), .read_cycle(rd), .fc(), .size(size),
        .wdata(wdata), .rdata(rdata), .dsack_n(as_n || !ack ? 2'b11 : 2'b00),
        .berr(1'b0), .ipl_n(3'd7), .cache_disable(1'b0), .peripheral_reset_n()
    );

    // A 32-bit port with a varying number of wait states.
    wire [3:0] lanes = (size == 1 ? 4'b1000 : size == 2 ? 4'b1100 :
                        size == 3 ? 4'b1110 : 4'b1111) >> addr[1:0];
    reg [2:0] wait_left = 0;
    integer lane;
    always @(posedge board) begin
        ack <= 0;
        if (as_n) begin
            wait_left <= delay;
        end else if (wait_left != 0) begin
            wait_left <= wait_left - 1'b1;
        end else if (!ack) begin
            ack <= 1;
            delay <= delay + 3'd3;
            rdata <= mem[addr[14:2]];
            if (!rd) for (lane = 0; lane < 4; lane = lane + 1)
                if (lanes[lane]) mem[addr[14:2]][8*lane +: 8] <= wdata[8*lane +: 8];
        end
    end

    reg [15:0] code [0:63];
    integer i;
    initial begin
        if ($value$plusargs("clock_id=%d", id)) clock_id = id[1:0];
        if ($test$plusargs("nofpu")) fpu_present = 0;
        for (i = 0; i < 8192; i = i + 1) mem[i] = 0;
        for (i = 0; i < 64; i = i + 1) code[i] = 16'h4e71;
        mem[0] = 32'h00007000;
        mem[1] = 32'h00001000;
        mem[11] = 32'h00001060;
        // FMOVE.L #2,FP0 / FSQRT.X FP0,FP1 / FMOVECR #0,FP2 / FMUL.X FP2,FP1
        {code[0], code[1], code[2], code[3]} = 64'hf23c_4000_0000_0002;
        {code[4], code[5], code[6], code[7]} = 64'hf200_0084_f200_5d00;
        {code[8], code[9]} = 32'hf200_08a3;
        // The save and restore around an idle power cycle: FMOVEM.X
        // FP0-FP7,-(A7) / FSAVE -(A7) / FMOVE.L #9,FP1 / FRESTORE (A7)+ /
        // FMOVEM.X (A7)+,FP0-FP7
        {code[10], code[11], code[12]} = 48'hf227_e0ff_f327;
        {code[13], code[14], code[15], code[16]} = 64'hf23c_4080_0000_0009;
        {code[17], code[18], code[19]} = 48'hf35f_f21f_d0ff;
        // FMOVE.D FP1,($2000) / FMOVE.L FP0,($2008) / FNOP
        {code[20], code[21], code[22]} = 48'hf238_7480_2000;
        {code[23], code[24], code[25]} = 48'hf238_6000_2008;
        {code[26], code[27]} = 32'hf280_0000;
        // MOVE.W #$600D,($2010) / BRA *
        {code[28], code[29], code[30], code[31]} = 64'h31fc_600d_2010_60fe;
        // $1060, the F-line handler: MOVE.W #$0F0F,($2010) / BRA *
        {code[48], code[49], code[50], code[51]} = 64'h31fc_0f0f_2010_60fe;
        for (i = 0; i < 32; i = i + 1) mem[1024 + i] = {code[2*i], code[2*i+1]};
        #1000000 reset_n = 1;
        for (i = 0; i < 100 && mem['h804] == 0; i = i + 1) #20000000;
        if (halted) $fatal(1, "CPU halted");
        if (!fpu_present) begin
            if (mem['h804][31:16] != 16'h0f0f) $fatal(1, "no F-line trap: %h", mem['h804]);
        end else begin
            // pi * sqrt(2)
            if (mem['h804][31:16] != 16'h600d) $fatal(1, "68882 program stopped: %h", mem['h804]);
            if ({mem['h800], mem['h801]} != 64'h4011_c583_1add_62e4 &&
                {mem['h800], mem['h801]} != 64'h4011_c583_1add_62e3)
                $fatal(1, "pi * sqrt(2) = %h%h", mem['h800], mem['h801]);
            if (mem['h802] != 2) $fatal(1, "FP0 not restored: %h", mem['h802]);
        end
        $display("PASS 68882 %s, clock ID %0d, %0t ps", fpu_present ? "present" : "absent",
                 clock_id, $time);
        $finish;
    end
endmodule
