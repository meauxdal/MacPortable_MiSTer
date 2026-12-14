// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

// Pseudo-VIA in the PowerBook Miscellaneous GLU. Register selects are
// spaced $200 bytes apart. PMINT goes to VIA1 CB1 independently of IFR.
module pb030_misc_glu (
    input  wire       clk,
    input  wire       reset,
    input  wire       write_reg,
    input  wire [3:0] reg_select,
    input  wire [7:0] write_data,
    output reg  [7:0] read_data,
    input  wire [7:0] pmu_data,
    input  wire       pmack_n,
    output wire       pmreq_n,
    output reg  [7:0] via_data,
    output reg  [7:0] port_b,
    input  wire       scsi_irq,
    input  wire       sound_irq,
    output wire       irq
);
    reg [6:0] enabled;
    wire [6:0] active = {2'b00, sound_irq, scsi_irq, 3'b000};
    assign irq = |(enabled & active);
    assign pmreq_n = port_b[2];

    always @* begin
        case (reg_select)
            4'd0: read_data = {port_b[7:2], pmack_n, port_b[0]};
            4'd1: read_data = pmu_data;
            4'd13: read_data = {irq, active};
            4'd14: read_data = {1'b0, enabled};
            default: read_data = 0;
        endcase
    end

    always @(posedge clk) begin
        if (reset) begin
            port_b <= 0;
            via_data <= 0;
            enabled <= 0;
        end else if (write_reg) begin
            case (reg_select)
                4'd0: port_b <= write_data & 8'hbd;
                4'd1: via_data <= write_data;
                4'd14: enabled <= write_data[7] ? enabled | write_data[6:0]
                                               : enabled & ~write_data[6:0];
                default: ;
            endcase
        end
    end
endmodule
