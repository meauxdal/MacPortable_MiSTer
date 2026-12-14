// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

// A Niagara framebuffer backed by a reserved 512 KiB region in MiSTer DDRAM.
// Two scanlines are cached in FPGA RAM. CPU and scanout share a single
// outstanding DDRAM transaction, with scanline fetches given priority.
module pb030_vsc_scanout (
    input  wire        clk,
    input  wire        mem_clk,
    input  wire        reset_n,
    input  wire        guest_reset_n,
    input  wire        slot_req,
    input  wire        slot_read,
    input  wire [17:0] slot_addr,
    input  wire [15:0] slot_wdata,
    input  wire [1:0]  slot_bytes,
    output reg         slot_done = 0,
    output reg  [15:0] slot_rdata,
    input  wire [82:0] timing,
    output reg         vblank_toggle = 0,
    output reg         display_on = 0,
    output reg         pixel_ce = 0,
    output reg         hs = 0, vs = 0, de = 0,
    output reg         pixel_valid = 0,
    output wire [1:0]  portrait,
    output reg  [7:0]  pixel_index,
    output wire [28:0] ddr_addr,
    output wire [7:0]  ddr_burst,
    output wire [63:0] ddr_din,
    output wire [7:0]  ddr_be,
    output wire        ddr_rd, ddr_we,
    input  wire        ddr_busy, ddr_valid,
    input  wire [63:0] ddr_dout
);
    // 64-bit address of physical byte $21E00000. The low DDRAM lane is
    // the first Mac byte of each beat.
    localparam [28:0] VRAM_BASE = 29'h43c0000;
    reg req = 0, reply = 0, pending = 0, cancelled = 0;
    reg [36:0] request_payload;
    reg [15:0] reply_data;
    (* async_reg = "true" *) reg [1:0] reply_sync = 0, req_sync = 0;
    (* async_reg = "true" *) reg [1:0] reset_sync = 0;
    always @(posedge mem_clk) begin
        reset_sync <= {reset_sync[0], reset_n};
        req_sync <= {req_sync[0], req};
    end
    always @(posedge clk) begin
        reply_sync <= {reply_sync[0], reply};
        slot_done <= 0;
        if (!reset_n) begin
            req <= 0;
            pending <= 0;
            cancelled <= 0;
        end else if (pending) begin
            if (!guest_reset_n) cancelled <= 1;
            if (reply_sync[1] == req) begin
                slot_rdata <= reply_data;
                slot_done <= guest_reset_n && !cancelled;
                pending <= 0;
            end
        end else if (guest_reset_n && slot_req && !slot_done) begin
            request_payload <= {slot_read, slot_addr, slot_wdata, slot_bytes};
            req <= !req;
            pending <= 1;
            cancelled <= 0;
        end
    end

    // A stable copy of the register bundle. Reprogramming the timing restarts
    // the raster and invalidates line tags even when a previous read is busy.
    (* async_reg = "true" *) reg [82:0] timing_meta = 0, timing_sync = 0;
    reg [82:0] active_timing = 0;
    always @(posedge mem_clk) begin
        timing_meta <= timing;
        timing_sync <= timing_meta;
        active_timing <= timing_sync;
    end
    wire timing_change = timing_sync != active_timing;
    wire powered, enable_vs, enable_hs, unblank;
    wire [2:0] depth;
    wire [7:0] h_front_reg, h_sync_reg, h_back_reg, h_active_reg;
    wire [10:0] v_front_reg, v_sync_reg, v_back_reg, v_active_reg;
    assign {powered, enable_vs, enable_hs, unblank, depth, h_front_reg, h_sync_reg, h_back_reg, h_active_reg,
            v_front_reg, v_sync_reg, v_back_reg, v_active_reg} = active_timing;

    wire known_raster = (h_active_reg == 32 && v_active_reg == 384) ||
                        (h_active_reg == 40 && (v_active_reg == 480 || v_active_reg == 870 ||
                                               v_active_reg == 818)) ||
                        (h_active_reg == 50 && v_active_reg == 600) ||
                        (h_active_reg == 52 && v_active_reg == 624);
    wire [10:0] width = known_raster ? {h_active_reg[6:0], 4'b0} : 11'd640;
    wire [10:0] height = known_raster ? v_active_reg : 11'd480;
    assign portrait = {height == 818, height == 870};
    wire vga = height == 480 && (!known_raster || h_sync_reg == 6);
    // VGA's porches have finer granularity than the 16-dot VSC counter.
    wire [10:0] h_front = vga ? 11'd16 : {h_front_reg[6:0], 4'b0};
    wire [10:0] h_sync = vga ? 11'd96 : {h_sync_reg[6:0], 4'b0};
    wire [10:0] h_back = vga ? 11'd48 : {h_back_reg[6:0], 4'b0};
    wire [10:0] v_front = known_raster ? v_front_reg : 11'd10;
    wire [10:0] v_sync = known_raster ? v_sync_reg : 11'd2;
    wire [10:0] v_back = known_raster ? v_back_reg : 11'd33;
    wire [10:0] hs_start = width + h_front, hs_end = hs_start + h_sync;
    wire [10:0] vs_start = height + v_front, vs_end = vs_start + v_sync;
    wire [10:0] h_last = hs_end + h_back - 1'b1, v_last = vs_end + v_back - 1'b1;
    wire [19:0] pixel_rate = height == 384 ? 20'd156672 :
                             height == 600 ? 20'd360000 :
                             height == 624 ? 20'd576288 :
                             |portrait ? 20'd572832 :
                             vga ? 20'd251750 : 20'd302400;
    reg [19:0] phase = 0;
    wire [20:0] phase_sum = {1'b0, phase} + {1'b0, pixel_rate};
    wire tick = phase_sum >= 21'd626688;
    wire [20:0] phase_next = tick ? phase_sum - 21'd626688 : phase_sum;

    reg [10:0] h = 0, v = 0;
    reg [18:0] line_base = 0;
    wire [1:0] byte_shift = 2'd3 - depth[1:0];
    wire [10:0] stride = width >> byte_shift;
    wire [10:0] next_line = v == v_last ? 11'd0 : v + 1'b1;
    wire [18:0] next_base = next_line == 0 ? 19'd0 : line_base + {8'd0, stride};
    wire scanning = powered && unblank && known_raster && depth <= 3 &&
                    !(height == 870 && depth == 3);
    always @(posedge mem_clk) begin
        display_on <= powered && enable_hs && enable_vs && known_raster;
        if (!powered || timing_change) begin
            phase <= 0;
            h <= 0;
            v <= v_last;
            line_base <= 0;
        end else begin
            phase <= phase_next[19:0];
            if (tick) begin
                if (h == h_last) begin
                    h <= 0;
                    v <= next_line;
                    line_base <= next_base;
                    if (next_line == height) vblank_toggle <= !vblank_toggle;
                end else h <= h + 1'b1;
            end
        end
    end

    (* ramstyle = "M10K, no_rw_check" *) reg [63:0] scanline [0:255];
    reg [1:0] line_valid = 0;
    reg [10:0] line_tag [0:1];
    reg [10:0] fetch_line;
    reg [6:0] fetch_word;
    reg [7:0] burst_length, beats_left;
    reg [1:0] cpu_lane;
    reg [63:0] ram_word;
    wire [11:0] fetch_bytes = {1'b0, stride} + {9'd0, next_base[2:0]} + 12'd7;
    wire want_line = scanning && next_line < height &&
                     (!line_valid[next_line[0]] || line_tag[next_line[0]] != next_line);

    // Pipeline RAM and CLUT lookups alongside the raster signals.
    wire [10:0] offset = (h >> byte_shift) + {8'd0, line_base[2:0]};
    reg [2:0] byte_lane, pixel_bits;
    reg ce_ram = 0, ce_index = 0, hs_ram, vs_ram, de_ram, valid_ram;
    reg hs_index, vs_index, de_index, valid_index;
    wire [7:0] pixel_byte = ram_word[8*byte_lane +: 8];
    wire [2:0] bit_position = 3'd7 - pixel_bits;
    always @(posedge mem_clk) begin
        ce_ram <= tick && powered && !timing_change;
        if (tick) begin
            ram_word <= scanline[{v[0], offset[9:3]}];
            byte_lane <= offset[2:0];
            pixel_bits <= h[2:0];
            hs_ram <= enable_hs && h >= hs_start && h < hs_end;
            vs_ram <= enable_vs && v >= vs_start && v < vs_end;
            de_ram <= h < width && v < height;
            valid_ram <= scanning && !timing_change && line_valid[v[0]] && line_tag[v[0]] == v;
        end
        ce_index <= ce_ram;
        hs_index <= hs_ram;
        vs_index <= vs_ram;
        de_index <= de_ram;
        valid_index <= valid_ram;
        case (depth)
            0: pixel_index <= {pixel_byte[bit_position], 7'h7f};
            1: pixel_index <= {pixel_byte[(3-pixel_bits[1:0])*2 +: 2], 6'h3f};
            2: pixel_index <= {pixel_byte[(pixel_bits[0] ? 0 : 4) +: 4], 4'hf};
            default: pixel_index <= pixel_byte;
        endcase
        pixel_ce <= ce_index;
        hs <= hs_index;
        vs <= vs_index;
        de <= de_index;
        pixel_valid <= valid_index;
    end

    localparam [2:0] IDLE=0, FETCH_CMD=1, FETCH_DATA=2, CPU_READ=3, CPU_DATA=4, CPU_WRITE=5;
    reg [2:0] state = IDLE;
    reg [28:0] address;
    reg [15:0] cpu_data;
    reg [1:0] cpu_bytes;
    reg discard_fetch;
    wire [63:0] cpu_write_word = {4{{cpu_data[7:0], cpu_data[15:8]}}};
    wire [15:0] cpu_read_word = ddr_dout[16*cpu_lane +: 16];
    assign ddr_addr = address;
    assign ddr_burst = state == FETCH_CMD || state == FETCH_DATA ? burst_length : 8'd1;
    assign ddr_rd = state == FETCH_CMD || state == CPU_READ;
    assign ddr_we = state == CPU_WRITE;
    assign ddr_din = cpu_write_word;
    assign ddr_be = ddr_we ? ({6'd0, cpu_bytes[0], cpu_bytes[1]} << (2*cpu_lane)) : 8'hff;

    always @(posedge mem_clk) begin
        if (!reset_sync[1]) begin
            state <= IDLE;
            reply <= 0;
            line_valid <= 0;
        end else begin
            if (timing_change) begin
                line_valid <= 0;
                discard_fetch <= 1;
            end
            case (state)
                IDLE: if (want_line && !timing_change) begin
                    fetch_line <= next_line;
                    address <= VRAM_BASE + {13'd0, next_base[18:3]};
                    fetch_word <= 0;
                    burst_length <= fetch_bytes[10:3];
                    beats_left <= fetch_bytes[10:3];
                    discard_fetch <= 0;
                    line_valid[next_line[0]] <= 0;
                    state <= FETCH_CMD;
                end else if (req_sync[1] != reply) begin
                    address <= VRAM_BASE + {13'd0, request_payload[35:20]};
                    {cpu_lane, cpu_data, cpu_bytes} <= request_payload[19:0];
                    state <= request_payload[36] ? CPU_READ : CPU_WRITE;
                end
                FETCH_CMD: if (!ddr_busy) state <= FETCH_DATA;
                FETCH_DATA: if (ddr_valid) begin
                    scanline[{fetch_line[0], fetch_word}] <= ddr_dout;
                    fetch_word <= fetch_word + 1'b1;
                    beats_left <= beats_left - 1'b1;
                    if (beats_left == 1) begin
                        if (!discard_fetch && !timing_change) begin
                            line_valid[fetch_line[0]] <= 1;
                            line_tag[fetch_line[0]] <= fetch_line;
                        end
                        state <= IDLE;
                    end
                end
                CPU_READ: if (!ddr_busy) state <= CPU_DATA;
                CPU_DATA: if (ddr_valid) begin
                    reply_data <= {cpu_read_word[7:0], cpu_read_word[15:8]};
                    reply <= req_sync[1];
                    state <= IDLE;
                end
                CPU_WRITE: if (!ddr_busy) begin
                    reply <= req_sync[1];
                    state <= IDLE;
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule
