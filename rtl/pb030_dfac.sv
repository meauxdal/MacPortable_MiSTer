// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

// Digital playback path of Apple's DFAC. VIA2 PB3, PB4 and PB0 are
// the serial data, bit clock and latch. The control byte is sent LSB first.
module pb030_dfac (
    input  wire               clk,
    input  wire               reset_n,
    input  wire               data,
    input  wire               clock,
    input  wire               latch,
    input  wire               sound_off,
    input  wire signed [15:0] sample_l,
    input  wire signed [15:0] sample_r,
    output wire signed [15:0] audio_l,
    output wire signed [15:0] audio_r
);
    reg clock_prev, latch_prev;
    reg [7:0] shift, setting;
    always @(posedge clk) begin
        if (!reset_n) begin
            clock_prev <= 0;
            latch_prev <= 0;
            shift <= 0;
            setting <= 0;
        end else begin
            clock_prev <= clock;
            latch_prev <= latch;
            if (clock && !clock_prev) shift <= {data, shift[7:1]};
            if (latch && !latch_prev)
                setting <= clock && !clock_prev ? {data, shift[7:1]} : shift;
        end
    end

    // Linear gain coefficients with 15 fractional bits, from -18 dB to 0 dB.
    reg signed [16:0] gain;
    always @* begin
        case (setting[7:5])
            3'd0: gain = 0;
            3'd1: gain = 4125;
            3'd2: gain = 5827;
            3'd3: gain = 8231;
            3'd4: gain = 11627;
            3'd5: gain = 16423;
            3'd6: gain = 23198;
            3'd7: gain = 32768;
        endcase
    end
    wire signed [32:0] mix_l = sample_l * gain;
    wire signed [32:0] mix_r = sample_r * gain;
    wire playing = reset_n && setting[1] && !sound_off;
    assign audio_l = playing ? mix_l[30:15] : 16'd0;
    assign audio_r = playing ? mix_r[30:15] : 16'd0;
endmodule
