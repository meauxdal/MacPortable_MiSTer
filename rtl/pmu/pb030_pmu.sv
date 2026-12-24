// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

// PowerBook 140/170 motherboard, drawing 050-0409 sheets 2, 3 and 6.
module pb030_pmu (
    input  wire        clk,
    input  wire        reset,
    input  wire        rom_wr,
    input  wire [12:0] rom_addr,
    input  wire [15:0] rom_data,
    input  wire        rom_bank,
    input  wire        rom_write_bank,
    input  wire        tick60,
    input  wire        rtc_1hz,
    input  wire        power_on,
    input  wire        charger_on,
    input  wire        anykey,
    input  wire        adb_dev_n,
    output wire        adb_host_n,
    input  wire        pmreq_n,
    input  wire [7:0]  via_data,
    output wire [7:0]  pmu_data,
    output wire        pmack_n,
    output wire        via_cb1,
    output wire        via_test,
    output wire        cpu_halt_n,
    output wire        cpu_reset_n,
    output wire        disp_blank,
    output wire        sound_off,
    // For the blackout trace
    output wire        ram_wr,
    output wire        rom_rd,
    output wire [15:0] mcu_addr,
    output wire [7:0]  ram_data
);
    // MiSTer WIDE data arrives low byte first, with host cycles spaced
    // apart. Send the high byte on the next fabric cycle.
    reg        high_pending = 0;
    reg [12:0] high_addr;
    reg [7:0]  high_data;
    reg        high_bank;
    always @(posedge clk) begin
        high_pending <= rom_wr;
        if (rom_wr) begin
            high_addr <= {rom_addr[12:1], 1'b1};
            high_data <= rom_data[15:8];
            high_bank <= rom_write_bank;
        end
    end

    wire [7:0] p0_out, p0_dir, p1_out, p1_dir, p2_out, p2_dir, p3_out, p3_dir;
    wire [3:0] p4_out, p4_dir;
    wire [2:0] adc_channel;
    reg  [7:0] adc_value;
    always @* begin
        case (adc_channel)
            3'd0: adc_value = 8'h7f; // brightness control
            3'd1: adc_value = 8'hff; // full battery
            3'd5: adc_value = 8'h40; // battery temperature
            3'd7: adc_value = 8'h10; // table select
            default: adc_value = 0;
        endcase
    end

    wire [7:0] p3_in = {pmreq_n, 2'b00, rtc_1hz, 4'b0000};
    wire [7:0] p3_pin = (p3_in & ~p3_dir) | (p3_out & p3_dir);
    assign cpu_halt_n = !reset && p3_pin[0];
    assign cpu_reset_n = !reset && p3_pin[1];
    assign via_test = p3_pin[2];
    assign via_cb1 = !p3_pin[5];
    assign pmack_n = p3_pin[6];
    assign pmu_data = p2_out & p2_dir;
    assign adb_host_n = !(p4_dir[0] && p4_out[0]);
    assign disp_blank = reset || !(p4_dir[2] && p4_out[2]);
    assign sound_off = reset || p3_pin[3] || (p0_out[5] && p0_dir[5]);

    // STOP CLK gates the PMU oscillator until the next 60 Hz edge.
    wire stop_pin = p1_out[2] && p1_dir[2];
    reg stop_d = 0, tick_d = 0, clk_stop = 0;
    always @(posedge clk) begin
        stop_d <= stop_pin;
        tick_d <= tick60;
        if (reset || (tick60 && !tick_d)) clk_stop <= 0;
        else if (stop_pin && !stop_d) clk_stop <= 1;
    end

    m50753 #(.DUAL_ROM(1)) mcu (
        .clk(clk), .reset(reset),
        .rom_wr(rom_wr || high_pending),
        .rom_addr(rom_wr ? {rom_addr[12:1], 1'b0} : high_addr),
        .rom_data(rom_wr ? rom_data[7:0] : high_data),
        .rom_bank(rom_bank), .rom_write_bank(rom_wr ? rom_write_bank : high_bank),
        .ext_we(1'b0), .ext_addr(8'd0), .ext_din(8'd0), .ext_q(),
        .cpu_ram_wr(ram_wr), .cpu_ram_addr(), .cpu_ram_data(ram_data), .cpu_rom_rd(rom_rd), .cpu_addr(mcu_addr),
        .p0_in(8'hff), .p0_out(p0_out), .p0_dir(p0_dir),
        .p1_in({4'b1000, charger_on, 1'b0, anykey, 1'b0}),
        .p1_out(p1_out), .p1_dir(p1_dir),
        .p2_in(via_data), .p2_out(p2_out), .p2_dir(p2_dir),
        .p3_in(p3_in), .p3_out(p3_out), .p3_dir(p3_dir),
        .p4_in({1'b1, 1'b0, adb_host_n & adb_dev_n, 1'b0}),
        .p4_out(p4_out), .p4_dir(p4_dir),
        .in_port({3'b001, power_on, 4'b0000}),
        .ad_channel(adc_channel), .ad_value(adc_value),
        .int1(tick60), .int2(1'b1), .clk_stop(clk_stop), .cycle_ce()
    );
endmodule
