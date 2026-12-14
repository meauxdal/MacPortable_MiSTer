// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

// VSC, Ariel DAC and AIV3 registers used by the Niagara declaration driver.
module pb030_vsc_regs (
    input  wire        clk,
    input  wire        reset_n,
    input  wire        write_reg,
    input  wire        read_reg,
    input  wire [1:0]  page,       // VSC, Ariel, AIV3
    input  wire [7:0]  addr,
    input  wire [7:0]  data_in,
    input  wire [2:0]  monitor,
    input  wire        vblank_toggle,
    output wire        irq,
    output reg  [7:0]  data_out,
    output wire [82:0] timing,
    input  wire        video_clk,
    input  wire [7:0]  pixel_index,
    output reg  [23:0] pixel_rgb
);
    reg [7:0] registers [0:127];
    reg [3:0] sense_drive;
    reg [7:0] dac_config, dac_addr;
    reg [1:0] component;
    reg [7:0] red, green;
    (* ramstyle = "M10K, no_rw_check" *) reg [23:0] palette [0:255];
    reg [7:0] aiv_config, power;
    reg [1:0] irq_enable;
    reg slot_enable, vbl_pending;
    (* async_reg = "true" *) reg [1:0] vblank_sync = 0;
    reg vblank_seen;

    // The extended codes are assembled by the ROM by grounding A, B
    // and C in turn and reading the other two lines.
    reg [2:0] sense;
    always @* begin
        case (monitor)
            3'd1: sense = 3'b010; // 12-inch RGB
            3'd2: sense = 3'b110; // 13-inch RGB
            3'd5: sense = 3'b001; // portrait
            default: sense = 3'b111;
        endcase
        sense = (sense & ~sense_drive[2:0]) |
                ({3{sense_drive[3]}} & sense_drive[2:0]);
        if (!sense_drive[3]) begin
            if (monitor == 3'd3 || monitor == 3'd4) begin // VGA adapter, code $17
                if (sense_drive[2]) sense[1] = 0;
                if (sense_drive[1]) sense[2] = 0;
            end
            if (monitor == 3'd6 && sense_drive[2]) sense[0] = 0; // 16-inch RGB, code $2D
            if (monitor == 3'd6 && sense_drive[0]) sense[2] = 0;
        end
    end

    wire horizontal_reg = addr >= 8'h40 && addr <= 8'h50 && addr[1:0] == 0;
    wire vertical_reg = addr >= 8'h54 && addr <= 8'h61 && !addr[1];
    wire implemented = addr == 8'h08 || addr == 8'h0c || addr == 8'h10 ||
                       horizontal_reg || vertical_reg || addr == 8'h70;
    wire [23:0] dac_read = palette[dac_addr];
    assign irq = vbl_pending && slot_enable && irq_enable[1];
    assign timing = {power[0] && registers[16][6] && monitor != 0,
                     registers[16][3:2], registers[16][5] && registers[16][0], registers[8][2:0],
                     registers[64], registers[68], registers[72], registers[76],
                     registers[85][2:0], registers[84], registers[89][2:0], registers[88],
                     registers[93][2:0], registers[92], registers[97][2:0], registers[96]};

    always @* begin
        data_out = 0;
        case (page)
            0: data_out = addr == 8'h04 ? {1'b0, sense, sense_drive} :
                          implemented ? registers[addr[6:0]] : 8'd0;
            1: case (addr)
                0: data_out = dac_addr;
                1: case (component)
                    0: data_out = dac_read[23:16];
                    1: data_out = dac_read[15:8];
                    default: data_out = dac_read[7:0];
                endcase
                2: data_out = dac_config;
                default: ;
            endcase
            2: case (addr)
                8'h02: data_out = {1'b1, !vbl_pending, 6'b111111};
                8'h03: data_out = {irq, 5'd0, vbl_pending && slot_enable, 1'b0};
                8'h10: data_out = aiv_config;
                8'h12: data_out = {1'b1, slot_enable, 6'd0};
                8'h13: data_out = {1'b1, 5'd0, irq_enable};
                8'h21: data_out = power;
                default: ;
            endcase
            default: ;
        endcase
    end

    always @(posedge video_clk) pixel_rgb <= palette[pixel_index];

    integer i;
    always @(posedge clk) begin
        vblank_sync <= {vblank_sync[0], vblank_toggle};
        vblank_seen <= vblank_sync[1];
        if (!reset_n) begin
            sense_drive <= 0;
            dac_addr <= 0;
            dac_config <= 0;
            component <= 0;
            aiv_config <= 0;
            power <= 0;
            irq_enable <= 0;
            slot_enable <= 0;
            vbl_pending <= 0;
            for (i = 0; i < 128; i = i + 1) registers[i] <= 0;
        end else begin
            if (vblank_seen != vblank_sync[1]) vbl_pending <= 1;
            if (write_reg && page == 0) begin
                if (addr == 8'h04) sense_drive <= data_in[3:0];
                else if (addr == 8'h14) vbl_pending <= 0;
                else if (implemented) registers[addr[6:0]] <= data_in;
            end
            if (write_reg && page == 2) begin
                case (addr)
                    8'h10: aiv_config <= data_in;
                    8'h12: if (data_in[6]) slot_enable <= data_in[7];
                    8'h13: irq_enable <= data_in[7] ? irq_enable | data_in[1:0] :
                                                      irq_enable & ~data_in[1:0];
                    8'h21: power <= data_in;
                    default: ;
                endcase
            end
            if (write_reg && page == 1) begin
                if (addr == 0) begin
                    dac_addr <= data_in;
                    component <= 0;
                end else if (addr == 2) dac_config <= data_in;
                else if (addr == 1) begin
                    case (component)
                        0: red <= data_in;
                        1: green <= data_in;
                        2: palette[dac_addr] <= {red, green, data_in};
                        default: ;
                    endcase
                end
            end
            if ((read_reg || write_reg) && page == 1 && addr == 1) begin
                component <= component == 2 ? 0 : component + 1'b1;
                if (component == 2) dac_addr <= dac_addr + 1'b1;
            end
        end
    end
endmodule
