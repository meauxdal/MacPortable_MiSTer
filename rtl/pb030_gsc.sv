// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

// Chips & Technologies 65210 (Dartanian). The same raster conventions as
// the DDC are used for MiSTer's 640 x 400, 60.15 Hz presentation.
module pb030_gsc (
    input  wire        clk,
    input  wire        reset_n,
    input  wire        lcd_blank,
    input  wire        vram_start,
    input  wire        reg_start,
    input  wire        read_cycle,
    input  wire [16:0] addr,
    input  wire [3:0]  byte_enable,
    input  wire [31:0] wdata,
    input  wire [7:0]  reg_wdata,
    output wire [31:0] rdata,
    output reg         vram_done,
    output reg         hsync = 1,
    output reg         vsync = 1,
    output reg         vblank_n = 0,
    output reg         de = 0,
    output wire [7:0]  luma
);
    reg [7:0] regs [0:31];
    integer i;
    always @(posedge clk) begin
        if (!reset_n) begin
            for (i = 0; i < 32; i = i + 1) regs[i] <= 0;
        end else if (reg_start && !read_cycle) regs[addr[4:0]] <= reg_wdata;
    end
    wire [7:0] reg_rdata = addr[4:0] == 5'd1 ? 8'd5 : regs[addr[4:0]];

    (* ramstyle = "M10K, no_rw_check" *) reg [7:0] vram_hi [0:65535];
    (* ramstyle = "M10K, no_rw_check" *) reg [7:0] vram_lo [0:65535];
    reg [15:0] cpu_word;
    wire [1:0] lanes = addr[1] ? byte_enable[1:0] : byte_enable[3:2];
    wire [15:0] bus_word = addr[1] ? wdata[15:0] : wdata[31:16];
    always @(posedge clk) begin
        vram_done <= vram_start;
        if (vram_start) begin
            if (read_cycle) cpu_word <= {vram_hi[addr[16:1]], vram_lo[addr[16:1]]};
            else begin
                if (lanes[1]) vram_hi[addr[16:1]] <= bus_word[15:8];
                if (lanes[0]) vram_lo[addr[16:1]] <= bus_word[7:0];
            end
        end
    end
    assign rdata = reg_start ? {4{reg_rdata}} : {2{cpu_word}};

    reg [10:0] x = 1217;
    reg [8:0] y = 426;
    reg [1:0] mode = 0;
    wire end_line = x == 1219;
    wire [10:0] next_x = end_line ? 11'd0 : x + 1'b1;
    wire [8:0] next_y = !end_line ? y : y == 426 ? 9'd0 : y + 1'b1;
    wire frame_end = end_line && y == 399;
    always @(posedge clk) begin
        x <= next_x;
        y <= next_y;
        de <= next_x < 640 && next_y < 400;
        vblank_n <= next_y < 400;
        hsync <= !(next_x >= 720 && next_x < 816);
        vsync <= !(next_y >= 412 && next_y < 416);
        if (frame_end) mode <= regs[4][1:0];
    end

    wire [3:0] last_pixel = mode == 0 ? 4'd15 : mode == 1 ? 4'd7 : 4'd3;
    wire [3:0] in_word = x[3:0] & last_pixel;
    wire next_line_active = y < 399 || y == 426;
    wire fetch = (next_line_active && x == 1218) ||
                 (de && x < 638 && in_word == last_pixel - 1'b1);
    wire load = (next_line_active && end_line) || (de && x < 639 && in_word == last_pixel);
    reg [15:0] scan_addr = 0, scan_word, pixels = 0;
    always @(posedge clk) begin
        if (fetch) scan_word <= {vram_hi[scan_addr], vram_lo[scan_addr]};
        if (frame_end) scan_addr <= 0;
        else if (load) scan_addr <= scan_addr + 1'b1;
        if (load) pixels <= scan_word;
        else case (mode)
            2'd0: pixels <= {pixels[14:0], 1'b0};
            2'd1: pixels <= {pixels[13:0], 2'b00};
            default: pixels <= {pixels[11:0], 4'b0000};
        endcase
    end

    wire [3:0] shade = mode == 0 ? {4{pixels[15]}} : mode == 1 ? {pixels[15:14], 2'b00} : pixels[15:12];
    assign luma = de && regs[4][5] && !lcd_blank ? {~shade, 4'hf} : 8'd0;
endmodule
