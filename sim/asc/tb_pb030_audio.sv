// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

`timescale 1ns/1ps

module tb_pb030_audio;
    reg clk = 0;
    always #5 clk = !clk;
    reg reset_n = 0, selected = 0, write_cycle = 0;
    reg data = 0, config_clk = 0, latch = 0, sound_off = 0;
    reg [11:2] addr = 0;
    reg [3:0] be = 0;
    reg [31:0] wdata = 0;
    wire [31:0] rdata;
    wire irq;
    wire signed [15:0] sample_l, sample_r, audio_l, audio_r;
    easc #(.SYS_CLK_HZ(1_000_000), .BASE_HZ(1000)) sound (
        .clk(clk), .nreset(reset_n), .ce(1'b1), .sel(selected), .write(write_cycle),
        .a(addr), .be(be), .wdata(wdata), .rdata(rdata), .irq(irq), .sample_l(sample_l), .sample_r(sample_r)
    );
    pb030_dfac dfac (
        .clk(clk), .reset_n(reset_n), .data(data), .clock(config_clk), .latch(latch),
        .sound_off(sound_off), .sample_l(sample_l), .sample_r(sample_r), .audio_l(audio_l), .audio_r(audio_r)
    );

    task set_dfac(input [7:0] setting);
        for (integer bit_index = 0; bit_index < 8; bit_index++) begin
            @(negedge clk);
            data = setting[bit_index];
            config_clk = 0;
            @(negedge clk);
            config_clk = 1;
        end
        @(negedge clk);
        config_clk = 0;
        latch = 1;
        @(negedge clk);
        latch = 0;
    endtask

    task store(input [11:0] byte_addr, input [7:0] value);
        @(negedge clk);
        addr = byte_addr[11:2];
        be = 4'b1000 >> byte_addr[1:0];
        wdata = {4{value}};
        selected = 1;
        write_cycle = 1;
        @(negedge clk);
        selected = 0;
    endtask

    initial begin
        repeat (2) @(negedge clk);
        reset_n = 1;
        set_dfac(8'he2);
        store(12'h801, 1);
        for (integer i = 0; i < 516; i++) store(12'h000, 8'he0);
        store(12'hf09, 0);
        wait (irq && sample_l > 0);
        @(negedge clk);
        if (audio_l !== sample_l || audio_r !== sample_r) $fatal(1, "DFAC unity playback");
        sound_off = 1;
        #1;
        if (audio_l != 0 || audio_r != 0) $fatal(1, "PMU mute");

        @(negedge clk);
        addr = 10'h201;
        selected = 1;
        write_cycle = 0;
        @(negedge clk);
        if (irq) $fatal(1, "EASC status read did not clear IRQ");
        $display("PASS EASC FIFO, half-empty interrupt, DFAC playback and mute");
        $finish;
    end
    initial #150_000 $fatal(1, "audio fixture timed out");
endmodule
