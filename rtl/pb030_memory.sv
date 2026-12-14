// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

`include "rtl/sdram_map.vh"

// The guest sees a 32-bit RAM/ROM port. Service it with up to two of the
// existing 16-bit SDRAM slots, and acknowledge only after the last slot.
module pb030_memory (
    input  wire        clk,
    input  wire        reset_n,
    input  wire        start,
    input  wire        rom,
    input  wire        niagara,
    input  wire        ext_vram,
    input  wire        read_cycle,
    input  wire [23:0] addr,
    input  wire [3:0]  byte_enable,
    input  wire [31:0] wdata,
    output reg  [31:0] rdata,
    output reg         done,
    output reg         slot_req = 0,
    output reg         slot_read,
    output wire [24:0] slot_addr,
    output wire [15:0] slot_wdata,
    output wire [1:0]  slot_bytes,
    input  wire        slot_done,
    input  wire [15:0] slot_rdata
);
    reg [24:0] word_base;
    reg [31:0] write_latch;
    reg [3:0] lanes;
    reg low_half;
    assign slot_addr = word_base + {24'd0, low_half};
    assign slot_wdata = low_half ? write_latch[15:0] : write_latch[31:16];
    assign slot_bytes = low_half ? lanes[1:0] : lanes[3:2];

    always @(posedge clk) begin
        done <= 0;
        if (!reset_n) begin
            slot_req <= 0;
        end else if (start && !slot_req) begin
            word_base <= rom ? (niagara ? `SDRAM_NIAGARA_ROM : `SDRAM_JAWS_ROM)
                              + {6'd0, addr[19:2], 1'b0}
                             : ext_vram ? `SDRAM_VSC_VRAM + {7'd0, addr[18:2], 1'b0}
                             : `SDRAM_RAM_BASE + {2'd0, addr[23:2], 1'b0};
            write_latch <= wdata;
            lanes <= byte_enable;
            low_half <= !read_cycle && !(|byte_enable[3:2]);
            slot_read <= read_cycle;
            slot_req <= 1;
        end else if (slot_req && slot_done) begin
            if (slot_read) begin
                if (low_half) rdata[15:0] <= slot_rdata;
                else rdata[31:16] <= slot_rdata;
            end
            if (!low_half && (slot_read || |lanes[1:0])) begin
                low_half <= 1;
            end else begin
                done <= 1;
                slot_req <= 0;
            end
        end
    end
endmodule
