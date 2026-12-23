// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

`include "rtl/pb030_bus.vh"

// Jaws CPU GLU. TG68K supplies physical addresses after PMMU translation.
// The GLU also accepts the low 24-bit ROM, video and I/O aliases.
module pb030_bus (
    input  wire        clk,
    input  wire        reset_n,
    input  wire        cpu_reset_n,
    input  wire        cpu_phi,
    input  wire [31:0] cpu_addr,
    input  wire        cpu_as_n,
    input  wire        cpu_ds_n,
    input  wire        cpu_read,
    input  wire [2:0]  cpu_fc,
    input  wire [1:0]  cpu_size,
    input  wire [31:0] cpu_wdata,
    output reg  [31:0] cpu_rdata,
    output reg  [1:0]  dsack_n,
    output reg         berr,
    output wire [2:0]  ipl_n,
    input  wire        via_irq,
    input  wire        misc_irq,
    input  wire        scc_irq,
    input  wire        fpu_present,
    input  wire        niagara,
    input  wire [3:0]  ram_mb,
    input  wire [1:0]  clock_id,
    input  wire        active_matrix,
    output reg         overlay = 1,
    output reg         power_cycle,
    output wire [1:0]  cpu_clock_id,
    output reg  [3:0]  target,
    output wire        ext_vram,
    output wire [1:0]  ext_page,    // VSC, Ariel, AIV3
    output wire [23:0] device_addr,
    output wire        device_start,
    output wire [3:0]  byte_enable,
    output reg  [7:0]  register_wdata,
    input  wire [31:0] device_rdata,
    input  wire        device_done,
    input  wire        device_error
);
    wire active = cpu_reset_n && !cpu_as_n && !cpu_ds_n;
    wire cpu_space = cpu_fc == 3'b111;
    wire low = cpu_addr[31:24] == 0;
    wire direct_rom = cpu_addr[31:26] == 6'h10 ||
                      (low && cpu_addr[23:20] == 4'h8);
    // Niagara's built-in VSC declaration ROM is the system ROM's last
    // 64 KiB, exposed in the top 64 KiB of NuBus slot E.
    wire slot_rom = niagara && cpu_addr[31:16] == 16'hfeff;
    assign ext_vram = niagara && !cpu_space && cpu_addr[31:19] == 13'h1fc2;
    // Slot E registers. The ROM's 24-bit map sends $E00000 to $FE000000,
    // its 32-bit map keeps $FEE00000. Accept both.
    wire ext_vsc = cpu_addr[31:8] == 24'hfeefe0 || cpu_addr[31:8] == 24'hfe0fe0;
    wire ext_ariel = cpu_addr[31:8] == 24'hfee0e0 || cpu_addr[31:8] == 24'hfe00e0;
    wire ext_aiv3 = cpu_addr[31:8] == 24'hfee000 || cpu_addr[31:8] == 24'hfe0000;
    assign ext_page = ext_ariel ? 2'd1 : ext_aiv3 ? 2'd2 : 2'd0;
    wire legacy_io = cpu_addr[31:25] == 7'h28;
    wire niagara_io = cpu_addr[31:20] == 12'h50f || cpu_addr[31:20] == 12'h500;
    wire io_space = (niagara ? niagara_io : legacy_io) || (low && cpu_addr[23:20] == 4'hf);
    wire lcd_space = niagara ? cpu_addr[31:28] == 4'h6 :
                     cpu_addr[31:16] == 16'hfee0 || (low && cpu_addr[23:16] == 8'he0);
    // Both ROMs probe native PSRAM in 2 MiB windows. Their SizeMem table
    // selects bank configuration zero for the supported 2 and 4 MiB
    // populations of 4-Mbit devices in the first group.
    wire [23:0] ram_limit = {ram_mb, 20'd0};
    wire [23:0] ram_addr = niagara ? cpu_addr[23:0] : {1'b0, cpu_addr[22:0]};
    // Niagara SizeMem probes $00E00000 and $00E00004 even on a 4 MiB
    // board. A vacant bank must acknowledge the access without a bus error.
    wire ram_space = niagara ? low && cpu_addr[23:20] < 15 :
                     cpu_addr[31:26] == 0 && (!low || cpu_addr[23:20] < 8);
    wire shadow = overlay && low && cpu_addr[23:20] == 0;

    assign device_addr = target == `PB030_RAM ? ram_addr :
                         slot_rom ? {8'h0f, cpu_addr[15:0]} : cpu_addr[23:0];
    assign ipl_n = ~(scc_irq ? 3'd4 : misc_irq ? 3'd2 : via_irq ? 3'd1 : 3'd0);

    // Dynamic bus sizing uses the high byte for 8-bit ports, high word
    // for 16-bit ports, and natural byte lanes for 32-bit ports.
    wire [3:0] size_mask = cpu_size == 2'b01 ? 4'b1000 :
                           cpu_size == 2'b10 ? 4'b1100 :
                           cpu_size == 2'b11 ? 4'b1110 : 4'b1111;
    assign byte_enable = size_mask >> cpu_addr[1:0];
    always @* begin
        case (cpu_addr[1:0])
            2'd0: register_wdata = cpu_wdata[31:24];
            2'd1: register_wdata = cpu_wdata[23:16];
            2'd2: register_wdata = cpu_wdata[15:8];
            2'd3: register_wdata = cpu_wdata[7:0];
        endcase
    end

    reg [1:0] width_ack;
    always @* begin
        target = `PB030_NONE;
        width_ack = 2'b00;
        if (cpu_space) begin
            if (cpu_addr[19:16] == 4'hf) target = `PB030_IACK;
            else if (fpu_present && cpu_addr[19:13] == 7'b0010001) target = `PB030_FPU;
        end else if (direct_rom || slot_rom || (cpu_read && shadow)) begin
            target = `PB030_ROM;
        end else if (ram_space) begin
            target = `PB030_RAM;
        end else if (lcd_space || ext_vram) begin
            target = `PB030_DISPLAY;
            width_ack = 2'b01;
        end else if (niagara && (ext_vsc || ext_ariel || ext_aiv3)) begin
            target = `PB030_EXT_REG;
            width_ack = 2'b10;
        end else if (io_space) begin
            width_ack = 2'b10;
            case (cpu_addr[19:13])
                7'h00: target = `PB030_VIA;
                7'h01: target = `PB030_MISC;
                7'h02: target = `PB030_SCC;
                7'h03: if (niagara || combo[0]) target = `PB030_SCSI_DMA;
                7'h08: target = `PB030_SCSI;
                7'h09: if (cpu_read && cpu_addr[12:2] == 11'h018 && (niagara || combo[0]))
                            target = `PB030_SCSI_DMA;
                7'h0a: target = `PB030_EASC;
                7'h0b: target = `PB030_SWIM;
                7'h10, 7'h0f: if (niagara) target = `PB030_GSC_REG;
                default: if (cpu_addr[19:18] == 2'b10) target = `PB030_JAWS;
            endcase
        end
    end

    reg [7:0] ram_wait, rom_wait, econo, refresh_mode, combo;
    reg [7:0] clock_select;
    reg [1:0] bank_a, bank_b, bank_c;
    reg [7:0] ponti_modem, ponti_sound, ponti_spi, ponti_backlight;
    reg sound_latch;
    wire [1:0] selected_clock = niagara || clock_select[0] ? clock_id : 2'd0;
    assign cpu_clock_id = !econo[1] ? selected_clock :
                          !niagara && selected_clock == 0 ? 2'd3 : 2'd0;
    wire [5:0] jaws_reg = cpu_addr[17:12];
    reg [7:0] jaws_rdata;
    always @* begin
        case (jaws_reg)
            6'h00: jaws_rdata = ram_wait;
            6'h04: jaws_rdata = econo;
            6'h06: jaws_rdata = rom_wait;
            6'h10: jaws_rdata = {6'd0, bank_a};
            6'h12: jaws_rdata = {6'd0, bank_b};
            6'h14: jaws_rdata = {6'd0, bank_c};
            6'h22: jaws_rdata = clock_select;
            6'h30: jaws_rdata = combo;
            6'h32: jaws_rdata = refresh_mode;
            6'h34: jaws_rdata = {6'd0, !active_matrix, clock_id != 0};
            default: jaws_rdata = 0;
        endcase
        if (niagara) begin
            case (jaws_reg)
                6'h16: case (cpu_addr[11:10])
                    2'd0: jaws_rdata = ponti_modem;
                    2'd1: jaws_rdata = {ponti_sound[7:4], sound_latch, ponti_sound[2:0]};
                    2'd2: jaws_rdata = ponti_spi;
                    2'd3: jaws_rdata = ponti_backlight;
                endcase
                6'h22, 6'h30: jaws_rdata = 0;
                6'h34: jaws_rdata = 8'hff;
                6'h36: jaws_rdata = clock_id == 2'd2 ? 8'd3 : 8'd2;
                default: ;
            endcase
        end
    end

    reg started, completed, responded;
    reg cycle_ack;
    reg [7:0] wait_left;
    wire empty_ram = target == `PB030_RAM && (ram_addr >= ram_limit || refresh_mode[0]);
    wire local_access = target == `PB030_JAWS || target == `PB030_IACK ||
                        empty_ram || (target == `PB030_ROM && !cpu_read);
    wire decoded = target != `PB030_NONE;
    assign device_start = reset_n && active && !started && decoded && !local_access;

    always @(posedge clk) begin
        power_cycle <= cycle_ack;
        if (!reset_n) begin
            overlay <= 1;
            ram_wait <= 0;
            rom_wait <= 0;
            econo <= 0;
            refresh_mode <= 0;
            combo <= 1;
            clock_select <= {7'd0, clock_id != 0};
            bank_a <= 0;
            bank_b <= 0;
            bank_c <= 0;
            ponti_modem <= 0;
            ponti_sound <= 0;
            ponti_spi <= 0;
            ponti_backlight <= 0;
            sound_latch <= 0;
        end else if (active && !started) begin
            // Ponti records sound chip writes even when EASC IRQs are masked.
            if (niagara && target == `PB030_EASC && !cpu_read) sound_latch <= 1;
            if (target == `PB030_ROM && cpu_read && direct_rom) overlay <= 0;
            if (target == `PB030_JAWS && !cpu_read) begin
                case (jaws_reg)
                    6'h00: ram_wait <= register_wdata;
                    6'h04: econo <= register_wdata;
                    6'h06: rom_wait <= register_wdata;
                    6'h10: bank_a <= register_wdata[1:0];
                    6'h12: bank_b <= register_wdata[1:0];
                    6'h14: bank_c <= register_wdata[1:0];
                    6'h16: if (niagara) begin
                        case (cpu_addr[11:10])
                            2'd0: ponti_modem <= register_wdata;
                            2'd1: begin
                                ponti_sound <= register_wdata;
                                if (register_wdata[2] && !ponti_sound[2]) sound_latch <= 0;
                            end
                            2'd2: ponti_spi <= register_wdata;
                            2'd3: ponti_backlight <= register_wdata;
                        endcase
                    end
                    6'h22: if (!niagara) clock_select <= register_wdata;
                    6'h30: if (!niagara) combo <= register_wdata;
                    6'h32: refresh_mode <= register_wdata;
                    default: ;
                endcase
            end
        end
    end

    always @(posedge clk) begin
        cycle_ack <= 0;
        if (!reset_n || !active) begin
            started <= 0;
            completed <= 0;
            responded <= 0;
            wait_left <= 0;
            dsack_n <= 2'b11;
            berr <= 0;
        end else begin
            started <= 1;
            if (!started)
                wait_left <= target == `PB030_ROM ? rom_wait :
                             target == `PB030_RAM ? ram_wait : 8'd0;
            else if (cpu_phi && wait_left != 0) wait_left <= wait_left - 1'b1;
            if (!completed && (local_access || device_done)) begin
                completed <= 1;
                cpu_rdata <= target == `PB030_JAWS ? {4{jaws_rdata}} :
                             empty_ram ? 32'hffffffff : device_rdata;
            end
            if (!responded) begin
                if (!decoded || device_error) begin
                    berr <= 1;
                    responded <= 1;
                end else if (started && completed && wait_left == 0) begin
                    dsack_n <= width_ack;
                    responded <= 1;
                    // Delay the CPU-only reset until the bus acknowledges
                    // the request. The RAM reset vectors stay mapped.
                    cycle_ack <= target == `PB030_JAWS && !cpu_read && jaws_reg == 6'h20;
                end
            end
        end
    end
endmodule
