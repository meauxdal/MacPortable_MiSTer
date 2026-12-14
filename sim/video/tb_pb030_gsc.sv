// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

`timescale 1ns/1ps

module tb_pb030_gsc;
    reg clk = 0;
    always #5 clk = !clk;
    reg reset_n = 0, lcd_blank = 0, vram_start = 0, reg_start = 0, read_cycle = 1;
    reg [16:0] addr = 0;
    reg [3:0] byte_enable = 4'b1100;
    reg [31:0] wdata = 0;
    reg [7:0] reg_wdata = 0;
    wire [31:0] rdata;
    wire vram_done, hsync, vsync, vblank_n, de;
    wire [7:0] luma;
    pb030_gsc gsc (.*);

    initial begin
        repeat (2) @(negedge clk);
        reset_n = 1;
        reg_start = 1;
        addr = 1;
        #1;
        if (rdata != 32'h05050505) $fatal(1, "Dartanian panel ID");
        @(negedge clk);
        addr = 4;
        read_cycle = 0;
        reg_wdata = 8'h22;
        @(negedge clk);
        reg_start = 0;
        byte_enable = 4'b1100;
        vram_start = 1;
        addr = 0;
        wdata = 32'h05af0000;
        @(negedge clk);
        read_cycle = 1;
        @(negedge clk);
        if (!vram_done || rdata != 32'h05af05af) $fatal(1, "VRAM word readback");
        vram_start = 0;

        wait (!vblank_n);
        wait (de);
        @(negedge clk);
        if (luma != 8'hff) $fatal(1, "first gray pixel %h", luma);
        @(negedge clk);
        if (luma != 8'haf) $fatal(1, "second gray pixel %h", luma);
        @(negedge clk);
        if (luma != 8'h5f) $fatal(1, "third gray pixel %h", luma);
        @(negedge clk);
        if (luma != 8'h0f) $fatal(1, "fourth gray pixel %h", luma);
        lcd_blank = 1;
        #1;
        if (luma != 0 || !de) $fatal(1, "PMU blanking should preserve raster timing");
        $display("PASS GSC panel ID, VRAM, 4-bit scanout and PMU blanking");
        $finish;
    end

    initial #12_000_000 $fatal(1, "GSC frame deadline");
endmodule
